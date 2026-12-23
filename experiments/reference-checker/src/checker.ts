import { formatType, type Access, type FunctionDeclaration, type Program, type Statement, type Type } from "./ast.ts";
import { checkTypes, mustConsume, type NameInfo } from "./types.ts";
import { buildOperations, type CallReference, type ClosureBody, type Graph, type Operation, type SignatureClaim, type Step } from "./operations.ts";
import { callerRoot, formatPath, getAccess, getFollowingStep, getPointedType, isBehind, isCellStep, isFollowing, isOpaque, isPointer, isUnknown, isSinglePlace, leavesValue, mayTouch, parsePath, type Path, type PathTools, type PointerType } from "./paths.ts";

// The checker for the model in docs/feature-designs/value-semantics/path-model.md.
// It covers the whole language of the prototype.

// The general rule that a program breaks.
export type Law = "types" | "L1 exclusive writer" | "L2 stable reader" | "L3 no dangling" | "L4 write permission" | "L5 one owner" | "L6 honest signature" | "L7 nothing forgotten";
export type Verdict = { accepted: true } | { accepted: false; law: Law; line: number; message: string };

// A lock on a place under one of its names, for as long as a reference that carries it is in use.
// `step` is the operation that made it. `isPermanent`: the name never gets outdated.
type Lock = { access: Access; place: Path; step: number; isPermanent?: boolean };
// What the checker knows about a reference: where it may point, and the locks it carries. After `val w = &x;`, the
// reference `&w.*` points at `x` and carries two locks, because its target has two names: `w.*` and `x`.
type Reference = { targets: Set<string>; locks: Set<Lock> };
// Every part of a state is a possible fact: it holds on some path to this point. So a merge is always a union.
type State = {
    // The references in memory, by the place that holds them. A closure is one entry, with all references it captured. A key such as `pair.first` follows no reference. The key
    // `values._` stands for the references in all elements of a list.
    references: Map<string, Reference>;
    // The locks whose path still names the place that was locked. A new value for `w` retires the lock on `w.*`.
    current: Set<Lock>;
    // The names whose value was moved away.
    moved: Set<string>;
    // The names and temporaries that may hold a value which must still be released: an open file, or memory in explicit mode.
    owing: Set<string>;
};

class Rejection extends Error {
    readonly law: Law;
    readonly line: number;

    constructor(law: Law, line: number, message: string) {
        super(message);
        this.law = law;
        this.line = line;
    }
}

const isInside = (cell: string, container: string): boolean => cell === container || cell.startsWith(`${container}.`);

function addAll<T>(target: Set<T>, items: Iterable<T>): boolean {
    const before = target.size;
    for (const item of items) {
        target.add(item);
    }

    return target.size !== before;
}

function cloneReference({ targets, locks }: Reference): Reference {
    return { targets: new Set(targets), locks: new Set(locks) };
}

function cloneState(state: State): State {
    return { references: new Map([...state.references].map(([cell, reference]) => [cell, cloneReference(reference)])), current: new Set(state.current), moved: new Set(state.moved), owing: new Set(state.owing) };
}

function addReference(references: Map<string, Reference>, cell: string, added: Reference): boolean {
    const existing = references.get(cell);
    if (!existing) {
        references.set(cell, cloneReference(added));

        return true;
    }
    const hasNewTargets = addAll(existing.targets, added.targets);

    return addAll(existing.locks, added.locks) || hasNewTargets;
}

// Adds the facts of `source` to `target`. Returns whether `target` changed.
function mergeInto(target: State, source: State): boolean {
    const changes = [addAll(target.current, source.current), addAll(target.moved, source.moved), addAll(target.owing, source.owing)];
    for (const [cell, reference] of source.references) {
        changes.push(addReference(target.references, cell, reference));
    }

    return changes.includes(true);
}

// The place that holds the references of `cell`. The values that were moved into a closure belong to its one entry.
const toHolder = (cell: string): string => cell.replace(/\.\^own$/, "");

const isTemporary = ([root]: Path): boolean => (root as string).startsWith("%");

const isCurrent = (state: State, lock: Lock): boolean => lock.isPermanent === true || state.current.has(lock);

// The reference that a place holds.
const getReference = (state: State, cell: string): Reference | undefined => state.references.get(toHolder(cell));

// The references inside the places, by their path inside the place. All places hold a value of the type.
function readReferences(state: State, cells: Iterable<string>, type: Type, paths: PathTools): Map<string, Reference> {
    const value = new Map<string, Reference>();
    for (const cell of cells) {
        for (const inner of paths.listInnerReferences(type)) {
            const reference = getReference(state, paths.toCell([...parsePath(cell), ...inner.path]));
            if (reference) {
                addReference(value, formatPath(inner.path), reference);
            }
        }
    }

    return value;
}

// Forgets the references inside a place. A place of the caller behind one of them, such as `@caller.a.*.near.*`, still exists.
function removeReferences(state: State, cell: string): void {
    for (const key of [...state.references.keys()]) {
        if (isInside(key, cell) && !leavesValue(parsePath(key.slice(cell.length + 1)))) {
            state.references.delete(key);
        }
    }
}

// Puts a value into a place. With several possible places, each of them may also keep its old value. The same holds for
// a place that stands for several places, such as all elements of a list.
// `isCertain`: the write happens for sure. A callee may store a reference only on some of its paths.
// `names`: paths that name the place for sure. A reference in `w` does not lock a path behind `w`, such as `w.*`: if the
// reference is in `w`, that path leads through the reference itself. This matters after `advance(&w)`.
function writeReferences(state: State, cells: Set<string>, value: Map<string, Reference>, paths: PathTools, names: Path[] = [], isCertain = true): void {
    for (const cell of cells) {
        if (isCertain && cells.size === 1 && isSinglePlace(parsePath(cell))) {
            removeReferences(state, cell);
        }
        for (const [relative, { targets, locks }] of value) {
            const holders = [parsePath(cell), ...names].map((name) => [...name, ...parsePath(relative)]).filter(isSinglePlace);
            const kept = [...locks].filter((lock) => !holders.some((holder) => isBehind(holder, lock.place)));
            addReference(state.references, toHolder(paths.toCell([...parsePath(cell), ...parsePath(relative)])), { targets, locks: new Set(kept) });
        }
    }
}

// A reference on the way of a path, and the steps from its target to the end of the path.
type Route = { reference: Reference; rest: Path };

// The places in memory that a path may name, and every reference that the path may follow on the way.
function resolvePath(state: State, path: Path, paths: PathTools): { cells: Set<string>; routes: Route[] } {
    let cells = new Set([paths.toCell(path.slice(0, 1))]);
    const routes: Route[] = [];
    for (const [index, step] of path.entries()) {
        const rest = path.slice(index + 1);
        if (index === 0) {
            continue;
        }
        if (!isFollowing(step)) {
            cells = new Set([...cells].map((cell) => paths.toCell([...parsePath(cell), step])));
        } else if (step.startsWith("~*")) {
            cells = followFold(state, cells, step, rest, routes, paths);
        } else {
            const references = [...cells].flatMap((cell) => getReference(state, cell) ?? []);
            routes.push(...references.map((reference) => ({ reference, rest })));
            cells = new Set(references.flatMap((reference) => [...reference.targets]));
        }
    }

    return { cells, routes };
}

// Every place of the wanted type that is reached from the places through one reference or more.
function followFold(state: State, cells: Set<string>, step: string, rest: Path, routes: Route[], paths: PathTools): Set<string> {
    const wanted: Type = paths.getTypeAt({ kind: "unit" }, [step]);
    const found = new Set<string>();
    const visited = new Set<string>();
    const pending = [...cells];
    while (pending.length > 0) {
        const cell = pending.pop() as string;
        if (visited.has(cell)) {
            continue;
        }
        visited.add(cell);
        for (const reference of readReferences(state, [cell], paths.getPathType(parsePath(cell)), paths).values()) {
            for (const target of reference.targets) {
                const type = paths.getPathType(parsePath(target));
                if (!paths.leadsTo(type, wanted)) {
                    continue;
                }
                pending.push(target);
                routes.push({ reference, rest: [step, ...rest] });
                // An unknown place may be of any type.
                for (const inner of isUnknown(type) ? [[]] : paths.listInnerPlacesOfType(type, wanted)) {
                    found.add(paths.toCell([...parsePath(target), ...inner]));
                    routes.push({ reference, rest: [...inner, ...rest] });
                }
            }
        }
    }

    return found;
}

// Gives the same object for the same lock, so that sets of locks work. `step` is the operation that makes the lock: two
// borrows of `w.*` in different branches are different locks, because `w` may get a new value after only one of them.
type LockTable = Map<string, Lock>;

function getLock(table: LockTable, step: number, access: Access, place: Path): Lock {
    const key = `${step} ${access} ${formatPath(place)}`;
    const lock = table.get(key) ?? { access, place, step };
    table.set(key, lock);

    return lock;
}

// Makes a reference to `path`. It locks its target under every name: the path itself, and for each reference on the way,
// the names that this reference has for its own target, followed by the rest of the path.
function createReference(state: State, access: Access, path: Path, step: number, table: LockTable, paths: PathTools): Reference {
    const { cells, routes } = resolvePath(state, path, paths);
    const ownLock = getLock(table, step, access, path);
    const locks = new Set([ownLock]);
    state.current.add(ownLock);
    for (const { reference, rest } of routes) {
        // A path to everything behind a closure makes a copy of the closure. The copy keeps the locks as they are: a closure
        // that owns a writer still needs its place for itself, also if the closure only reads.
        if (rest.length === 0 && path.at(-1) === "?") {
            addAll(locks, reference.locks);
        }
        // A closure holds references to places of different types. Not every one of them has the rest of the path.
        for (const parentLock of [...reference.locks].filter((held) => paths.hasPath(paths.getPathType(held.place), rest))) {
            const lock = getLock(table, step, access, rest.length === 0 ? parentLock.place : paths.fold([...parentLock.place, ...rest]));
            locks.add(lock);
            // A name that starts with an old name is an old name too.
            if (isCurrent(state, parentLock)) {
                state.current.add(lock);
            }
        }
    }

    return { targets: cells, locks };
}

function mergeReferences(references: Reference[]): Reference {
    return { targets: new Set(references.flatMap((reference) => [...reference.targets])), locks: new Set(references.flatMap((reference) => [...reference.locks])) };
}

// Every reference that is reached from the places, with the places that hold them.
function listReached(state: State, cells: Iterable<string>, paths: PathTools): Map<string, Reference> {
    const found = new Map<string, Reference>();
    const visited = new Set<string>();
    const pending = [...cells];
    while (pending.length > 0) {
        const cell = pending.pop() as string;
        if (visited.has(cell)) {
            continue;
        }
        visited.add(cell);
        const type = paths.getPathType(parsePath(cell));
        const holders = isUnknown(type) ? [cell] : paths.listInnerReferences(type).map((inner) => paths.toCell([...parsePath(cell), ...inner.path]));
        for (const holder of holders.map(toHolder)) {
            const reference = getReference(state, holder);
            if (reference) {
                found.set(holder, reference);
                pending.push(...reference.targets);
            }
        }
    }

    return found;
}

// A reference that was moved, and may now point at a part of its target. It keeps the names that it had for the target, so it
// is no new way to it.
function moveReference(state: State, reference: Reference, part: Path, access: Access, table: LockTable, paths: PathTools): Reference {
    if (part.length === 0) {
        return reference;
    }
    const hasPart = (place: Path): boolean => paths.hasPath(paths.getPathType(place), part);
    const locks = [...reference.locks]
        .filter(({ place }) => hasPart(place))
        .map((held) => {
            const lock = getLock(table, held.step, access, paths.fold([...held.place, ...part]));
            if (isCurrent(state, held)) {
                state.current.add(lock);
            }

            return lock;
        });

    return { targets: new Set([...reference.targets].map(parsePath).filter(hasPart).map((target) => paths.toCell([...target, ...part]))), locks: new Set(locks) };
}

// The reference that a call makes: a borrow of one of the sources, or one of the references that the function moved.
const createCallReference = (state: State, { access, sources, moved }: CallReference, step: number, table: LockTable, paths: PathTools): Reference =>
    mergeReferences([
        ...sources.map((source) => createReference(state, access, source, step, table, paths)),
        ...moved.flatMap(({ holder, part }) => [...resolvePath(state, holder, paths).cells].flatMap((cell) => getReference(state, cell) ?? []).map((reference) => moveReference(state, reference, part, access, table, paths))),
    ]);

// A closure that writes may move references between places that its body sees as one fold. The type does not show which
// places these are. So all places with the same position in the same recursive type count.
function mixBehindClosures(state: State, cells: Iterable<string>, paths: PathTools): { cells: Set<string>; reference: Reference }[] {
    const holdersByPosition = new Map<string, Set<string>>();
    for (const [holder, reference] of listReached(state, cells, paths)) {
        if (paths.getPathType(parsePath(holder)).kind !== "function" || ![...reference.locks].some((lock) => lock.access === "write")) {
            continue;
        }
        const pending = [...reference.targets];
        const visited = new Set<string>();
        while (pending.length > 0) {
            const place = pending.pop() as string;
            if (visited.has(place)) {
                continue;
            }
            visited.add(place);
            const type = paths.getPathType(parsePath(place));
            for (const node of paths.listInnerNodes(type)) {
                for (const inner of paths.listInnerReferences(node.type)) {
                    const cell = toHolder(paths.toCell([...parsePath(place), ...node.path, ...inner.path]));
                    const position = `${(node.type as { name: string }).name} ${formatPath(inner.path)}`;
                    holdersByPosition.set(position, new Set([...(holdersByPosition.get(position) ?? []), cell]));
                }
            }
            for (const inner of paths.listInnerReferences(type)) {
                pending.push(...(getReference(state, paths.toCell([...parsePath(place), ...inner.path]))?.targets ?? []));
            }
        }
    }

    return [...holdersByPosition.values()].map((holders) => ({ cells: holders, reference: mergeReferences([...holders].flatMap((holder) => state.references.get(holder) ?? [])) }));
}

// The step of the references that a function body starts with.
const entryStep = -1;

// Whether a value of the type must be released before it ends.
type MustRelease = (type: Type) => boolean;

// The state at the start of a function body: every reference in a parameter points at its own unknown place, and locks it.
function createEntryState(declaration: FunctionDeclaration | null, paths: PathTools, mustRelease: MustRelease): State {
    const owned = declaration?.parameters.filter((parameter) => parameter.owned && mustRelease(parameter.type)) ?? [];
    const state: State = { references: new Map(), current: new Set(), moved: new Set(), owing: new Set(owned.map((parameter) => parameter.name)) };
    const visited = new Set<string>();
    const visit = (cell: string, type: Type): void => {
        if (visited.has(cell)) {
            return;
        }
        visited.add(cell);
        for (const inner of paths.listInnerReferences(type)) {
            const holderType = inner.type as PointerType;
            const holder = paths.toCell([...parsePath(cell), ...inner.path]);
            const target = paths.toCell([...(isInside(holder, callerRoot) ? [] : [callerRoot]), ...parsePath(holder), getFollowingStep(holderType)]);
            const lock: Lock = { access: getAccess(holderType), place: parsePath(target), step: entryStep };
            state.references.set(holder, { targets: new Set([target]), locks: new Set([lock]) });
            state.current.add(lock);
            if (isOpaque(holderType)) {
                // Whatever the captures lead to is the same unknown place.
                state.references.set(target, { targets: new Set([target]), locks: new Set([lock]) });
            } else {
                visit(target, getPointedType(holderType));
            }
        }
    };
    declaration?.parameters.forEach((parameter) => visit(parameter.name, parameter.type));
    paths.captured.forEach((name) => visit(paths.toCell([name]), paths.getPathType([name])));

    return state;
}

// Computes the state after an operation.
function applyOperation(before: State, operation: Operation, step: number, table: LockTable, paths: PathTools, mustRelease: MustRelease): State {
    const state = cloneState(before);
    const retireLocks = (isRetired: (locked: Path) => boolean): void => {
        for (const lock of [...state.current]) {
            if (isRetired(lock.place)) {
                state.current.delete(lock);
            }
        }
    };
    // After a new value for `w`, the path `w.*` names another place, so the locks on it end. A reference that carries such
    // a lock still locks the old place under its other names. The path `w` itself still names the same place.
    const retireBehind = (place: Path): void => retireLocks((locked) => isBehind(place, locked));
    // L7: a new value in `into` makes the name or temporary owe a release.
    const noteOwner = (into: Path): void => {
        const type = paths.getPathType(into);
        // A `drain` loop frees its hidden list itself. Only the elements can be forgotten.
        const isDrained = (into[0] as string).startsWith("@for") && type.kind === "list";
        if (mustRelease(isDrained ? type.element : type)) {
            state.owing.add(into[0] as string);
        }
    };
    switch (operation.kind) {
        case "junction":
        case "attempt":
        case "leave":
            break;
        case "make":
            noteOwner(operation.into);
            break;
        case "create": {
            const source = formatPath(operation.from);
            const place = [...operation.owner, operation.cell];
            const value = readReferences(state, [source], paths.getPathType(operation.from), paths);
            removeReferences(state, source);
            writeReferences(state, resolvePath(state, place, paths).cells, value, paths);
            writeReferences(state, new Set([paths.toCell(operation.into)]), new Map([["", createReference(state, operation.access, place, step, table, paths)]]), paths);
            break;
        }
        case "release":
            removeReferences(state, formatPath(operation.from));
            state.owing.delete(operation.from[0] as string);
            break;
        case "borrow": {
            const reference = createReference(state, operation.access, operation.place, step, table, paths);
            writeReferences(state, new Set([paths.toCell(operation.into)]), new Map([["", reference]]), paths);
            break;
        }
        case "bundle": {
            const held = operation.parts.flatMap((part) => [...readReferences(state, [part], paths.getPathType([part]), paths).values()]);
            operation.parts.forEach((part) => {
                removeReferences(state, part);
                state.owing.delete(part);
            });
            noteOwner(operation.into);
            writeReferences(state, new Set([paths.toCell(operation.into)]), new Map([["", mergeReferences(held)]]), paths);
            break;
        }
        case "copy":
        case "take":
        case "move": {
            const value = readReferences(state, resolvePath(state, operation.place, paths).cells, paths.getPathType(operation.place), paths);
            writeReferences(state, new Set([paths.toCell(operation.into)]), value, paths);
            noteOwner(operation.into);
            if (operation.kind === "move") {
                state.owing.delete(operation.place[0] as string);
                removeReferences(state, formatPath(operation.place));
                state.moved.add(operation.place[0] as string);
            }
            break;
        }
        case "call": {
            // Everything comes from the state before the call, so the order of the references does not matter.
            const createWrite = (item: CallReference): { cells: Set<string>; names: Path[]; reference: Reference } => ({
                cells: resolvePath(state, item.into, paths).cells,
                names: item.names,
                reference: createCallReference(state, item, step, table, paths),
            });
            const results = operation.results.map(createWrite);
            const stores = operation.stores.map(createWrite);
            const mixedByClosures = mixBehindClosures(state, operation.arguments, paths).map((item) => ({ ...item, names: [] }));
            operation.arguments.forEach((argument) => {
                removeReferences(state, argument);
                state.owing.delete(argument);
            });
            if (!operation.canFail) {
                noteOwner(operation.into);
            }
            removeReferences(state, paths.toCell(operation.into));
            for (const { cells, names, reference } of [...results, ...stores, ...mixedByClosures]) {
                writeReferences(state, cells, new Map([["", reference]]), paths, names, false);
            }
            break;
        }
        case "store": {
            const source = formatPath(operation.from);
            const value = readReferences(state, [source], paths.getPathType(operation.from), paths);
            const { cells } = resolvePath(state, operation.place, paths);
            removeReferences(state, source);
            // The path of the store names the changed place for sure. So does the place's own name, if there is only one place.
            for (const name of [operation.place, ...(cells.size === 1 ? [...cells].map(parsePath) : [])]) {
                if (isSinglePlace(name)) {
                    retireBehind(name);
                }
            }
            writeReferences(state, cells, value, paths, [operation.place]);
            state.owing.delete(operation.from[0] as string);
            if (operation.place.length === 1) {
                state.moved.delete(operation.place[0] as string);
            }
            if (operation.place.length === 1 || isTemporary(operation.place)) {
                noteOwner(operation.place);
            }
            break;
        }
        case "end":
            for (const name of operation.names) {
                retireLocks((locked) => locked[0] === name);
                removeReferences(state, name);
                state.moved.delete(name);
                state.owing.delete(name);
            }
            break;
    }

    return state;
}

// Computes the state before every step, merged over all paths that reach it. The facts only grow, so this ends.
function computeStates({ steps, entry, paths }: Graph, entryState: State, mustRelease: MustRelease): Map<number, State> {
    const table: LockTable = new Map();
    const states = new Map<number, State>([[entry, entryState]]);
    const pending = [entry];
    while (pending.length > 0) {
        const index = pending.pop() as number;
        const step = steps[index] as Step;
        const after = applyOperation(states.get(index) as State, step.operation, index, table, paths, mustRelease);
        for (const successor of step.successors) {
            const existing = states.get(successor);
            if (!existing) {
                states.set(successor, cloneState(after));
            }
            if (!existing || mergeInto(existing, after)) {
                pending.push(successor);
            }
        }
    }

    return states;
}

// The part of a path before it first leaves the value: the place that holds the first reference on the way.
function getHolder(path: Path, paths: PathTools): string | null {
    const position = path.findIndex(isFollowing);

    return position < 0 ? null : paths.toCell(path.slice(0, position));
}

// The references that an operation reads, as places. A temporary stands for every reference in it. Everything behind them follows from the state.
// A borrow hands out the references inside its place: `*w` lets the new reference follow `w`. So it counts as a read of `w`.
function listUses(operation: Operation, paths: PathTools): string[] {
    if (operation.kind === "junction" || operation.kind === "attempt" || operation.kind === "make" || operation.kind === "end") {
        return [];
    }
    if (operation.kind === "release") {
        return [formatPath(operation.from)];
    }
    if (operation.kind === "create") {
        const ownerHolder = getHolder(operation.owner, paths);

        return [formatPath(operation.from), ...(ownerHolder === null ? [] : [ownerHolder])];
    }
    if (operation.kind === "call") {
        return operation.arguments;
    }
    if (operation.kind === "bundle") {
        return operation.parts;
    }
    if (operation.kind === "leave") {
        // The caller may read everything behind the parameters later.
        return [...(operation.result === null ? [] : [operation.result]), callerRoot];
    }
    const holder = getHolder(operation.place, paths);
    const uses = holder === null ? [] : [holder];
    if (operation.kind === "store") {
        uses.push(formatPath(operation.from));
    } else if (holder === null) {
        uses.push(...paths.listInnerReferences(paths.getPathType(operation.place)).map((inner) => paths.toCell([...operation.place, ...inner.path])));
    }

    return uses;
}

// The names and fields whose old value is gone after the operation.
function listReplaced(operation: Operation, paths: PathTools): string[] {
    const listCertain = (place: Path): string[] => (!leavesValue(place) && isSinglePlace(parsePath(paths.toCell(place))) ? [paths.toCell(place)] : []);
    switch (operation.kind) {
        case "junction":
        case "attempt":
        case "make":
        case "release":
        case "leave":
            return [];
        case "end":
            return operation.names;
        case "store":
            return listCertain(operation.place);
        default:
            return listCertain(operation.into);
    }
}

// Computes, for every step, the references whose value the step or a later one reads.
function computeUsed({ steps, paths }: Graph): Set<string>[] {
    const uses = steps.map((step) => listUses(step.operation, paths));
    const replaced = steps.map((step) => listReplaced(step.operation, paths));
    const used = uses.map((names) => new Set(names));
    let hasChanged = true;
    while (hasChanged) {
        hasChanged = false;
        for (const [index, step] of steps.entries()) {
            const later = step.successors.flatMap((successor) => [...(used[successor] as Set<string>)]);
            const kept = later.filter((name) => !(replaced[index] as string[]).some((place) => isInside(name, place)));
            hasChanged = addAll(used[index] as Set<string>, kept) || hasChanged;
        }
    }

    return used;
}

// The locks that count at a point: those of the references in use, and of everything these references reach.
function listActiveLocks(state: State, used: Set<string>, paths: PathTools): Lock[] {
    const listInside = (place: string): string[] =>
        place === callerRoot
            ? [...state.references.keys()].filter((cell) => isInside(cell, callerRoot))
            : isUnknown(paths.getPathType(parsePath(place)))
              ? [toHolder(place)]
              : paths.listInnerReferences(paths.getPathType(parsePath(place))).map((inner) => toHolder(paths.toCell([...parsePath(place), ...inner.path])));
    const reached = new Set<string>();
    const pending = [...used];
    const active = new Set<Lock>();
    while (pending.length > 0) {
        const place = pending.pop() as string;
        if (reached.has(place)) {
            continue;
        }
        reached.add(place);
        for (const cell of listInside(place)) {
            const reference = getReference(state, cell);
            if (reference) {
                pending.push(...reference.targets);
                addAll(active, reference.locks);
            }
        }
    }

    return [...active].filter((lock) => isCurrent(state, lock));
}

// Whether every reference on the way can write.
const canWriteThrough = (place: Path, paths: PathTools): boolean =>
    place.every((step, position) => !isFollowing(step) || step.startsWith("~*") || getAccess(paths.getPathType(place.slice(0, position)) as PointerType) === "write");

// L4: every reference on the way must be a write reference. Without one, the name itself must be a `var`.
function isWritable(place: Path, { names, paths }: Graph): boolean {
    const holders = place.flatMap((step, position) => (isFollowing(step) ? [paths.getPathType(place.slice(0, position)) as PointerType] : []));
    if (holders.length === 0) {
        return (names.get(place[0] as string) as NameInfo).mutable;
    }

    return holders.every((holder) => getAccess(holder) === "write");
}

// L6: when a function returns, each reference that the caller can see points where the signature allows it.
// Without a promise, a holder must keep a reference that the function found there. It may point at the same place as before
// and still be another reference, for example after `slice[1] = &slice[0].*;`, or if a fold stands for both targets.
// The signature must also name every way to the target that can write. After `slot.* = b;`, the result `*slot.*.*` points
// at `b.*`, but the caller can write that place through `slot` too.
function checkPromises(operation: Extract<Operation, { kind: "leave" }>, line: number, state: State, entryState: State, paths: PathTools): void {
    const promisedByHolder = new Map<string, Set<string>>();
    for (const holder of entryState.references.keys()) {
        if (isInside(holder, callerRoot)) {
            promisedByHolder.set(holder, new Set());
        }
    }
    const capturedPlaces = [...paths.captured].map((name) => paths.toCell([name]));
    const fromCaptures = new Set<string>();
    // A fold has one step for each type of a cycle. So the parts of `~*Cell` are not inside it by name, but at `~*Rest`.
    const listWithParts = (cell: string): string[] => [cell, ...paths.listInnerNodes(paths.getPathType(parsePath(cell))).map((node) => paths.toCell([...parsePath(cell), ...node.path]))];
    const resolveAllowed = (allowed: Path[]): string[] => allowed.flatMap((path) => [...resolvePath(entryState, path, paths).cells].flatMap(listWithParts));
    // The places in memory that the signature speaks about, each with the claim for it.
    const pending: { cell: string; claim: number }[] = [];
    // For a reference behind a parameter: the places to which the function may have made a new way.
    const handedOverByHolder = new Map<string, Set<string>>();
    for (const { holder, allowed, isNew, isFromCaptures, claim } of operation.promises) {
        if (isFromCaptures) {
            fromCaptures.add(paths.toCell(holder));
        }
        const places = resolveAllowed(allowed);
        for (const cell of isNew ? [paths.toCell(holder)] : resolvePath(entryState, holder, paths).cells) {
            promisedByHolder.set(cell, new Set([...(promisedByHolder.get(cell) ?? []), ...places]));
            if (!isNew) {
                handedOverByHolder.set(cell, new Set([...(handedOverByHolder.get(cell) ?? []), ...resolveAllowed((operation.claims[claim] as SignatureClaim).handedOver)]));
            }
            pending.push({ cell, claim });
        }
    }
    const reject = (place: string, problem: string): never => {
        throw new Rejection("L6 honest signature", line, `${problem} '${place.replace(`${callerRoot}.`, "")}' after the call, which the signature does not say`);
    };
    const isInPlace = (target: string, place: string): boolean => {
        // `action.?` stands for everything behind the closure, so also for `action.~*int`.
        const behind = place.endsWith(".?") ? place.slice(0, -2) : null;
        if (behind !== null && isInside(target, behind)) {
            return target !== behind && isFollowing(parsePath(target.slice(behind.length + 1))[0] as string);
        }

        return isInside(target, place) && !leavesValue(parsePath(target.slice(place.length + 1)));
    };
    // `handedOver`: null if the reference may be a new way to every promised place.
    const checkHolder = (holder: string, promised: Set<string>, handedOver: Set<string> | null): void => {
        const reference = state.references.get(holder);
        const original = entryState.references.get(holder);
        const known = original?.targets ?? new Set<string>();
        const isIn = (target: string, places: Set<string>): boolean =>
            (places === promised && fromCaptures.has(holder) && capturedPlaces.some((place) => isInside(target, place))) || [...places].some((place) => isInPlace(target, place));
        const target = [...(reference?.targets ?? [])].find((candidate) => !isIn(candidate, promised) && !isIn(candidate, known));
        if (target !== undefined) {
            reject(target, "a reference may point into");
        }
        const unannounced = [...known].filter((place) => !isIn(place, promised));
        const isForeign = (lock: Lock): boolean => {
            if (!isCurrent(state, lock) || lock.place[0] !== callerRoot || original?.locks.has(lock)) {
                return false;
            }
            if (lock.step !== entryStep && canWriteThrough(lock.place, paths)) {
                return !isIn(paths.toCell(lock.place), handedOver ?? promised);
            }
            if (isIn(paths.toCell(lock.place), promised)) {
                return false;
            }
            // A reference from another holder, and a new reader. The new reader is no news if both places are one for the
            // caller too, such as two elements of a list. That does not hold for a fold.
            const isNews = lock.step === entryStep || lock.place.some((step) => step.startsWith("~"));

            return isNews && unannounced.some((place) => mayTouch(lock.place, parsePath(place), "behind"));
        };
        const foreign = [...(reference?.locks ?? [])].find(isForeign);
        if (foreign) {
            reject(formatPath(foreign.place), "the caller may reach a reference another way, through");
        }
    };
    promisedByHolder.forEach((promised, holder) => checkHolder(holder, promised, handedOverByHolder.get(holder) ?? null));
    // The names in a signature hold at any depth. The caller has never seen the new places that the function made, so it can
    // only know from the names what is in them. For its own places the names must be right too, or the signature would lie.
    const visited = new Set<string>();
    while (pending.length > 0) {
        const { cell, claim } = pending.pop() as { cell: string; claim: number };
        if (visited.has(`${cell} ${claim}`)) {
            continue;
        }
        visited.add(`${cell} ${claim}`);
        const { isResult, parts } = operation.claims[claim] as SignatureClaim;
        for (const target of getReference(state, cell)?.targets ?? []) {
            const isNewPlace = parsePath(target).some(isCellStep);
            const type = paths.getPathType(parsePath(target));
            for (const part of parts.filter(({ path }) => paths.hasPath(type, path))) {
                const holder = toHolder(paths.toCell([...parsePath(target), ...part.path]));
                const { allowed, handedOver } = operation.claims[part.claim] as SignatureClaim;
                const places = resolveAllowed(allowed ?? []);
                if (!isNewPlace) {
                    const wrong = [...(allowed === null ? [] : (getReference(state, holder)?.targets ?? []))].find((candidate) => !places.some((place) => isInPlace(candidate, place)));
                    if (wrong !== undefined) {
                        reject(wrong, `a reference behind ${isResult ? "the result" : "a parameter"} may point into`);
                    }
                } else {
                    checkHolder(holder, new Set(places), isResult ? null : new Set(resolveAllowed(handedOver)));
                }
                pending.push({ cell: holder, claim: part.claim });
            }
        }
    }
}

// Whether the way from `place` to the locked place goes through a read reference.
function isBehindReader(place: Path, locked: Path, paths: PathTools): boolean {
    if (place.some((step, index) => step !== locked[index])) {
        return false;
    }
    const isReader = (type: Type): boolean => isPointer(type) && getAccess(type) === "read";

    return locked.slice(place.length).some((step, index) => {
        const type = paths.getPathType(locked.slice(0, place.length + index));

        // A step such as `~*Node` hides which references it follows. So all of them must be read references.
        return step.startsWith("~*") ? paths.listReachedTypes(type).every((reached) => !isPointer(reached) || isReader(reached)) : isReader(type);
    });
}

// Checks one operation against the general rules.
function checkOperation({ operation, line }: Step, state: State, entryState: State, used: Set<string>, graph: Graph, mustRelease: MustRelease): void {
    const active = listActiveLocks(state, used, graph.paths);
    // L1 and L2. `reach`: "place" covers only the memory of the place. "behind" also covers everything behind its references.
    const checkAccess = (place: Path, access: Access, reach: "place" | "behind"): void => {
        for (const lock of active) {
            // No path leads from an owner to its hidden places. So a read of the owner does not reach them.
            const isHiddenPlace = lock.place.slice(place.length).some(isCellStep) && !place.some(isCellStep);
            const canOnlyRead = access === "read" || isBehindReader(place, lock.place, graph.paths);
            if (!mayTouch(lock.place, place, reach) || (canOnlyRead && (lock.access === "read" || isHiddenPlace))) {
                continue;
            }
            const law: Law = lock.access === "write" ? "L1 exclusive writer" : "L2 stable reader";
            throw new Rejection(law, line, `'${formatPath(place)}' is ${access === "read" ? "read" : "written"}, but a ${lock.access} reference to '${formatPath(lock.place)}' is still in use`);
        }
    };
    const forget = (name: string, type: Type, how: string): never => {
        const what = name.startsWith("%") ? `a ${formatType(type)}` : name.startsWith("@for") ? "the elements that the loop did not reach" : `the ${formatType(type)} in '${name}'`;
        throw new Rejection("L7 nothing forgotten", line, `${what} may still have to be freed or closed, but ${how}`);
    };
    if (operation.kind === "leave") {
        checkPromises(operation, line, state, entryState, graph.paths);

        return;
    }
    if (operation.kind === "end") {
        const dangling = active.find((lock) => operation.names.includes(lock.place[0] as string) && !leavesValue(lock.place));
        if (dangling) {
            throw new Rejection("L3 no dangling", line, `'${formatPath(dangling.place)}' ends here, but a reference to it is still in use`);
        }
        const forgotten = operation.names.find((name) => state.owing.has(name) && name !== operation.emptied);
        if (forgotten !== undefined) {
            forget(forgotten, graph.paths.getPathType([forgotten]), "it ends here");
        }

        return;
    }
    if (operation.kind === "create") {
        if (state.moved.has(operation.owner[0] as string)) {
            throw new Rejection("L5 one owner", line, `'${operation.owner[0]}' may have been moved and is used again`);
        }
        checkAccess(operation.owner, "read", "place");

        return;
    }
    // A call needs no check of its own: making the arguments was checked, and they stay locked until the call.
    if (!("place" in operation)) {
        return;
    }
    const { place } = operation;
    const isWholeStore = operation.kind === "store" && place.length === 1;
    if (state.moved.has(place[0] as string) && !isWholeStore) {
        throw new Rejection("L5 one owner", line, `'${place[0]}' may have been moved and is used again`);
    }
    const isWrite = operation.kind === "store" ? operation.mode !== "fill" : operation.kind === "take" || (operation.kind === "borrow" && operation.access === "write");
    // A loop empties its own hidden list, which is no `var`.
    const isHidden = (place[0] as string).startsWith("@for");
    if (isWrite && !isHidden && !isWritable(place, graph)) {
        throw new Rejection("L4 write permission", line, `'${formatPath(place)}' cannot be written`);
    }
    if (operation.kind === "move" && graph.paths.captured.has(place[0] as string)) {
        throw new Rejection("L5 one owner", line, `'${place[0]}' belongs outside the closure, so the closure cannot move it out`);
    }
    if (operation.kind === "move" && place.length > 1) {
        throw new Rejection("L5 one owner", line, `'${formatPath(place)}' is a part of another value, so it cannot be moved out`);
    }
    if (operation.kind === "store" && operation.mode === "assign") {
        // A name of this body may be empty. For any other place, only the type tells whether it holds an owner.
        const type = graph.paths.getPathType(place);
        const isOwnName = isWholeStore && !graph.paths.captured.has(place[0] as string);
        if (isOwnName ? state.owing.has(place[0] as string) : mustRelease(type)) {
            forget(formatPath(place), type, "the assignment drops it. `replace` gives it back instead");
        }
    }
    if (operation.kind === "store") {
        checkAccess(place, "write", "place");
    } else {
        checkAccess(place, operation.kind === "move" || isWrite ? "write" : "read", "behind");
    }
}

function checkBody(graph: Graph, entryState: State, mustRelease: MustRelease): Verdict {
    const states = computeStates(graph, cloneState(entryState), mustRelease);
    const used = computeUsed(graph);
    // The graph is built from the end to the start, so the last step comes first in the program.
    for (const index of [...states.keys()].sort((left, right) => right - left)) {
        try {
            checkOperation(graph.steps[index] as Step, states.get(index) as State, entryState, used[index] as Set<string>, graph, mustRelease);
        } catch (error) {
            if (error instanceof Rejection) {
                return { accepted: false, law: error.law, line: error.line, message: error.message };
            }
            throw error;
        }
    }

    return { accepted: true };
}

// A closure body is checked like the body of a function that names no places.
function declareClosure({ expression, resultType }: ClosureBody): FunctionDeclaration {
    return {
        name: `the closure on line ${expression.line}`,
        trusted: false,
        typeParameters: [],
        places: [],
        parameters: expression.parameters.map((parameter) => ({ ...parameter, owned: true })),
        resultType,
        body: expression.body,
        result: expression.result,
        fallible: false,
        line: expression.line,
        resultLine: expression.endLine,
        endLine: expression.endLine,
    };
}

// Checks each function body once, against its signature. A call uses only the signature.
export function checkProgram(program: Program): Verdict {
    const types = checkTypes(program);
    if (!types.ok) {
        return { accepted: false, law: "types", line: types.line, message: types.message };
    }
    const mustRelease = (type: Type): boolean => mustConsume(type, types.structures, program.explicitFrees);
    const checkWithClosures = (body: Statement[], declaration: FunctionDeclaration | null, captured?: Set<string>): Verdict => {
        const graph = buildOperations(body, declaration, types, captured);
        const verdict = checkBody(graph, createEntryState(declaration, graph.paths, mustRelease), mustRelease);
        if (!verdict.accepted) {
            return verdict;
        }
        for (const closure of graph.closures) {
            const inner = checkWithClosures(closure.expression.body, declareClosure(closure), closure.captured);
            if (!inner.accepted) {
                return inner;
            }
        }

        return verdict;
    };
    for (const declaration of [...program.functions.filter(({ trusted }) => !trusted), null]) {
        const verdict = checkWithClosures(declaration?.body ?? program.body, declaration);
        if (!verdict.accepted) {
            return verdict;
        }
    }

    return { accepted: true };
}
