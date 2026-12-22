import type { Access, FunctionDeclaration, Program, Type } from "../ast.ts";
import { checkTypes, listReferencePaths, type NameInfo } from "../types.ts";
import { buildOperations, getFollowingStep, getPathType, getPointedType, getTypeAt, isSinglePlace, leavesValue, listFollowingSteps, UnsupportedError, type CallReference, type Graph, type Operation, type Path, type PointerType, type Step, type TypeInfo } from "./operations.ts";

// The checker for the model in docs/feature-designs/value-semantics/path-model.md.
// It covers numbers, structures, references, branches, loops, blocks, functions, boxes and lists. Other programs throw an `UnsupportedError`.

// The general rule that a program breaks.
export type Law = "types" | "L1 exclusive writer" | "L2 stable reader" | "L3 no dangling" | "L4 write permission" | "L5 one owner" | "L6 honest signature";
export type Verdict = { accepted: true } | { accepted: false; law: Law; line: number; message: string };

// A lock on a place under one of its names, for as long as a reference that carries it is in use.
// `step` is the operation that made it.
type Lock = { access: Access; place: Path; step: number };
// What the checker knows about a reference: where it may point, and the locks it carries. After `val w = &x;`, the
// reference `&w.*` points at `x` and carries two locks, because its target has two names: `w.*` and `x`.
type Reference = { targets: Set<string>; locks: Set<Lock> };
// Every part of a state is a possible fact: it holds on some path to this point. So a merge is always a union.
type State = {
    // The references in memory, by the place that holds them. A key such as `pair.first` follows no reference. The key
    // `values._` stands for the references in all elements of a list.
    references: Map<string, Reference>;
    // The locks whose path still names the place that was locked. A new value for `w` retires the lock on `w.*`.
    current: Set<Lock>;
    // The names whose value was moved away.
    moved: Set<string>;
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

const formatPath = (path: Path): string => path.join(".");

const isInside = (cell: string, container: string): boolean => cell === container || cell.startsWith(`${container}.`);

const toCellPath = (cell: string): Path => cell.split(".");

const isPrefix = (prefix: Path, path: Path): boolean => prefix.length <= path.length && prefix.every((step, index) => step === path[index]);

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
    return { references: new Map([...state.references].map(([cell, reference]) => [cell, cloneReference(reference)])), current: new Set(state.current), moved: new Set(state.moved) };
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
    const changes = [addAll(target.current, source.current), addAll(target.moved, source.moved)];
    for (const [cell, reference] of source.references) {
        changes.push(addReference(target.references, cell, reference));
    }

    return changes.includes(true);
}

// The references inside the places, by their path inside the place, such as `.first`.
function readReferences(state: State, cells: Set<string>): Map<string, Reference> {
    const value = new Map<string, Reference>();
    for (const cell of cells) {
        for (const [key, reference] of state.references) {
            if (isInside(key, cell)) {
                addReference(value, key.slice(cell.length), reference);
            }
        }
    }

    return value;
}

function removeReferences(state: State, cell: string): void {
    for (const key of [...state.references.keys()]) {
        if (isInside(key, cell)) {
            state.references.delete(key);
        }
    }
}

const isBehind = (place: Path, path: Path): boolean => isPrefix(place, path) && leavesValue(path.slice(place.length));

// Puts a value into a place. With several possible places, each of them may also keep its old value. The same holds for
// a place that stands for all elements of a list.
// `isCertain`: the write happens for sure. A callee may store a reference only on some of its paths.
// `names`: paths that name the place for sure. A reference in `w` does not lock a path behind `w`, such as `w.*`: if the
// reference is in `w`, that path leads through the reference itself. This matters after `advance(&w)`.
function writeReferences(state: State, cells: Set<string>, value: Map<string, Reference>, names: Path[] = [], isCertain = true): void {
    for (const cell of cells) {
        const isOnePlace = isSinglePlace(toCellPath(cell));
        if (isCertain && cells.size === 1 && isOnePlace) {
            removeReferences(state, cell);
        }
        for (const [relative, { targets, locks }] of value) {
            const steps = relative === "" ? [] : toCellPath(relative.slice(1));
            const places = [toCellPath(cell), ...names].map((name) => [...name, ...steps]).filter(isSinglePlace);
            addReference(state.references, `${cell}${relative}`, { targets, locks: new Set([...locks].filter((lock) => !places.some((place) => isBehind(place, lock.place)))) });
        }
    }
}

// The places in memory that a path may name. A step that follows a reference or a slice goes to its
// targets. `followed` lists the references on the way, one set for each such step.
function resolvePath(state: State, path: Path): { cells: Set<string>; followed: Reference[][] } {
    let cells = new Set([path[0] as string]);
    const followed: Reference[][] = [];
    for (const step of path.slice(1)) {
        if (!leavesValue([step])) {
            cells = new Set([...cells].map((cell) => `${cell}.${step}`));
            continue;
        }
        const references = [...cells].flatMap((cell) => state.references.get(cell) ?? []);
        followed.push(references);
        cells = new Set(references.flatMap((reference) => [...reference.targets]));
    }

    return { cells, followed };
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
function createReference(state: State, access: Access, path: Path, step: number, table: LockTable): Reference {
    const { cells, followed } = resolvePath(state, path);
    const ownLock = getLock(table, step, access, path);
    const locks = new Set([ownLock]);
    state.current.add(ownLock);
    for (const [index, position] of listFollowingSteps(path).entries()) {
        const rest = path.slice(position + 1);
        for (const parentLock of (followed[index] as Reference[]).flatMap((reference) => [...reference.locks])) {
            const lock = getLock(table, step, access, [...parentLock.place, ...rest]);
            locks.add(lock);
            // A name that starts with an old name is an old name too.
            if (state.current.has(parentLock)) {
                state.current.add(lock);
            }
        }
    }

    return { targets: cells, locks };
}

// The reference that a call makes: a borrow of one of the sources.
function createCallReference(state: State, { access, sources }: CallReference, step: number, table: LockTable): Reference {
    const references = sources.map((source) => createReference(state, access, source, step, table));

    return { targets: new Set(references.flatMap((reference) => [...reference.targets])), locks: new Set(references.flatMap((reference) => [...reference.locks])) };
}

// The memory of the caller that a function body can reach. It has no name in the body, only the paths through parameters.
const callerRoot = "@caller";

// The step of the references that a function body starts with.
const entryStep = -1;

// The state at the start of a function body: every reference in a parameter points at its own unknown place, and locks it.
function createEntryState(declaration: FunctionDeclaration | null, types: TypeInfo): State {
    const state: State = { references: new Map(), current: new Set(), moved: new Set() };
    const visit = (cell: string, type: Type): void => {
        for (const relative of listReferencePaths(type, types.structures)) {
            const holder = relative === "" ? cell : `${cell}.${relative}`;
            const holderType = getTypeAt(type, relative === "" ? [] : toCellPath(relative), types.structures) as PointerType;
            const target = `${holder.startsWith(callerRoot) ? holder : `${callerRoot}.${holder}`}.${getFollowingStep(holderType)}`;
            const lock: Lock = { access: holderType.access, place: toCellPath(target), step: entryStep };
            state.references.set(holder, { targets: new Set([target]), locks: new Set([lock]) });
            state.current.add(lock);
            visit(target, getPointedType(holderType));
        }
    };
    declaration?.parameters.forEach((parameter) => visit(parameter.name, parameter.type));

    return state;
}

// Computes the state after an operation.
function applyOperation(before: State, operation: Operation, step: number, table: LockTable): State {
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
    switch (operation.kind) {
        case "junction":
        case "leave":
            break;
        case "borrow": {
            const reference = createReference(state, operation.access, operation.place, step, table);
            writeReferences(state, new Set([formatPath(operation.into)]), new Map([["", reference]]));
            break;
        }
        case "copy":
        case "take":
        case "move": {
            const value = readReferences(state, resolvePath(state, operation.place).cells);
            writeReferences(state, new Set([formatPath(operation.into)]), value);
            if (operation.kind === "move") {
                removeReferences(state, formatPath(operation.place));
                state.moved.add(operation.place[0] as string);
            }
            break;
        }
        case "call": {
            // Everything comes from the state before the call, so the order of the references does not matter.
            const results = operation.results.map((result) => ({ cells: new Set([formatPath(result.into)]), reference: createCallReference(state, result, step, table) }));
            const stores = operation.stores.map((store) => ({ names: store.names, cells: resolvePath(state, store.into).cells, reference: createCallReference(state, store, step, table) }));
            operation.arguments.forEach((argument) => removeReferences(state, argument));
            removeReferences(state, formatPath(operation.into));
            results.forEach(({ cells, reference }) => writeReferences(state, cells, new Map([["", reference]])));
            stores.forEach(({ cells, names, reference }) => writeReferences(state, cells, new Map([["", reference]]), names, false));
            break;
        }
        case "store": {
            const source = formatPath(operation.from);
            const value = readReferences(state, new Set([source]));
            const { cells } = resolvePath(state, operation.place);
            removeReferences(state, source);
            // The path of the store names the changed place for sure. So does the place's own name, if there is only one place.
            for (const name of [operation.place, ...(cells.size === 1 ? [...cells].map(toCellPath) : [])]) {
                if (isSinglePlace(name)) {
                    retireBehind(name);
                }
            }
            writeReferences(state, cells, value, [operation.place]);
            if (operation.place.length === 1) {
                state.moved.delete(operation.place[0] as string);
            }
            break;
        }
        case "end":
            for (const name of operation.names) {
                retireLocks((locked) => locked[0] === name);
                removeReferences(state, name);
                state.moved.delete(name);
            }
            break;
    }

    return state;
}

// Computes the state before every step, merged over all paths that reach it. The facts only grow, so this ends.
function computeStates({ steps, entry }: Graph, entryState: State): Map<number, State> {
    const table: LockTable = new Map();
    const states = new Map<number, State>([[entry, entryState]]);
    const pending = [entry];
    while (pending.length > 0) {
        const index = pending.pop() as number;
        const step = steps[index] as Step;
        const after = applyOperation(states.get(index) as State, step.operation, index, table);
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
function getHolder(path: Path): string | null {
    const [position] = listFollowingSteps(path);

    return position === undefined ? null : formatPath(path.slice(0, position));
}

// The references that an operation reads, as places. A temporary stands for every reference in it. Everything behind them follows from the state.
// A borrow hands out the references inside its place: `*w` lets the new reference follow `w`. So it counts as a read of `w`.
function listUses(operation: Operation, types: TypeInfo): string[] {
    if (operation.kind === "junction" || operation.kind === "end") {
        return [];
    }
    if (operation.kind === "call") {
        return operation.arguments;
    }
    if (operation.kind === "leave") {
        // The caller may read everything behind the parameters later.
        return [operation.result, callerRoot];
    }
    const listInside = (cell: string): string[] => listReferencePaths(getPathType(operation.place, types), types.structures).map((relative) => (relative === "" ? cell : `${cell}.${relative}`));
    const holder = getHolder(operation.place);
    const uses = holder === null ? [] : [holder];
    if (operation.kind === "store") {
        uses.push(formatPath(operation.from));
    } else if (holder === null) {
        uses.push(...listInside(formatPath(operation.place)));
    }

    return uses;
}

// The names and fields whose old value is gone after the operation.
function listReplaced(operation: Operation): string[] {
    switch (operation.kind) {
        case "junction":
        case "leave":
            return [];
        case "end":
            return operation.names;
        case "store":
            return getHolder(operation.place) === null && isSinglePlace(operation.place) ? [formatPath(operation.place)] : [];
        default:
            return [formatPath(operation.into)];
    }
}

// Computes, for every step, the references whose value the step or a later one reads.
function computeUsed({ steps }: Graph, types: TypeInfo): Set<string>[] {
    const uses = steps.map((step) => listUses(step.operation, types));
    const replaced = steps.map((step) => listReplaced(step.operation));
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
function listActiveLocks(state: State, used: Set<string>): Lock[] {
    const reached = new Set<string>();
    const pending = [...used];
    const active = new Set<Lock>();
    while (pending.length > 0) {
        const container = pending.pop() as string;
        for (const [cell, reference] of state.references) {
            if (isInside(cell, container) && !reached.has(cell)) {
                reached.add(cell);
                pending.push(...reference.targets);
                addAll(active, reference.locks);
            }
        }
    }

    return [...active].filter((lock) => state.current.has(lock));
}

// L4: every reference on the way must be a write reference. Without one, the name itself must be a `var`.
function isWritable(place: Path, types: TypeInfo): boolean {
    const holders = listFollowingSteps(place).map((position) => getPathType(place.slice(0, position), types) as PointerType);
    if (holders.length === 0) {
        return (types.names.get(place[0] as string) as NameInfo).mutable;
    }

    return holders.every((holder) => holder.access === "write");
}

// L6: when a function returns, each reference that the caller can see points where the signature allows it.
// Without an arrow, a reference may point where it pointed before, but it must be one that the function got. After
// `slice[1] = &slice[0].*;`, two elements lead to the same place, and the signature does not tell the caller.
function checkPromises(operation: Extract<Operation, { kind: "leave" }>, line: number, state: State, entryState: State): void {
    const promisedByHolder = new Map<string, Set<string>>();
    for (const holder of entryState.references.keys()) {
        if (holder.startsWith(callerRoot)) {
            promisedByHolder.set(holder, new Set());
        }
    }
    for (const { holder, allowed, isNew } of operation.promises) {
        const places = allowed.flatMap((path) => [...resolvePath(entryState, path).cells]);
        for (const cell of isNew ? [formatPath(holder)] : resolvePath(entryState, holder).cells) {
            promisedByHolder.set(cell, new Set([...(promisedByHolder.get(cell) ?? []), ...places]));
        }
    }
    for (const [holder, promised] of promisedByHolder) {
        const reference = state.references.get(holder);
        const known = entryState.references.get(holder)?.targets ?? new Set<string>();
        const isIn = (target: string, places: Set<string>): boolean => [...places].some((place) => isInside(target, place) && !leavesValue(toCellPath(target.slice(place.length))));
        const target = [...(reference?.targets ?? [])].find((candidate) => !isIn(candidate, promised) && !isIn(candidate, known));
        if (target !== undefined) {
            throw new Rejection("L6 honest signature", line, `a reference may point into '${target.replace(`${callerRoot}.`, "")}' after the call, which the signature does not say`);
        }
        const isLinked = (lock: Lock): boolean => lock.step !== entryStep && lock.access === "write" && state.current.has(lock) && [...known].some((place) => !isIn(place, promised) && isPrefix(toCellPath(place), lock.place));
        const link = [...(reference?.locks ?? [])].find(isLinked);
        if (link) {
            throw new Rejection("L6 honest signature", line, `two references may lead to '${formatPath(link.place.slice(1))}' after the call, which the signature does not say`);
        }
    }
}

// Checks one operation against the general rules.
function checkOperation({ operation, line }: Step, state: State, entryState: State, used: Set<string>, types: TypeInfo): void {
    const active = listActiveLocks(state, used);
    // L1 and L2. `reach`: "place" covers only the memory of the place. "behind" also covers everything behind its references.
    const checkAccess = (place: Path, access: Access, reach: "place" | "behind"): void => {
        for (const lock of active) {
            const isTouched = isPrefix(lock.place, place) || (isPrefix(place, lock.place) && (reach === "behind" || !isBehind(place, lock.place)));
            if (!isTouched || (lock.access === "read" && access === "read")) {
                continue;
            }
            const law: Law = lock.access === "write" ? "L1 exclusive writer" : "L2 stable reader";
            throw new Rejection(law, line, `'${formatPath(place)}' is ${access === "read" ? "read" : "written"}, but a ${lock.access} reference to '${formatPath(lock.place)}' is still in use`);
        }
    };
    // A call needs no check of its own: making the arguments was checked, and they stay locked until the call.
    if (operation.kind === "junction" || operation.kind === "call") {
        return;
    }
    if (operation.kind === "leave") {
        checkPromises(operation, line, state, entryState);

        return;
    }
    if (operation.kind === "end") {
        const dangling = active.find((lock) => operation.names.includes(lock.place[0] as string) && !leavesValue(lock.place));
        if (dangling) {
            throw new Rejection("L3 no dangling", line, `'${formatPath(dangling.place)}' ends here, but a reference to it is still in use`);
        }

        return;
    }
    const { place } = operation;
    const isWholeStore = operation.kind === "store" && place.length === 1;
    if (state.moved.has(place[0] as string) && !isWholeStore) {
        throw new Rejection("L5 one owner", line, `'${place[0]}' may have been moved and is used again`);
    }
    const isWrite = operation.kind === "store" ? !operation.isNew : operation.kind === "take" || (operation.kind === "borrow" && operation.access === "write");
    // A loop empties its own hidden list, which is no `var`.
    const isHidden = (place[0] as string).startsWith("__for");
    if (isWrite && !isHidden && !isWritable(place, types)) {
        throw new Rejection("L4 write permission", line, `'${formatPath(place)}' cannot be written`);
    }
    if (operation.kind === "move" && place.length > 1) {
        throw new Rejection("L5 one owner", line, `'${formatPath(place)}' is a part of another value, so it cannot be moved out`);
    }
    if (operation.kind === "store") {
        checkAccess(place, "write", "place");
    } else {
        checkAccess(place, operation.kind === "move" || isWrite ? "write" : "read", "behind");
    }
}

function checkBody(graph: Graph, entryState: State, types: TypeInfo): Verdict {
    const states = computeStates(graph, cloneState(entryState));
    const used = computeUsed(graph, types);
    // The graph is built from the end to the start, so the last step comes first in the program.
    for (const index of [...states.keys()].sort((left, right) => right - left)) {
        try {
            checkOperation(graph.steps[index] as Step, states.get(index) as State, entryState, used[index] as Set<string>, types);
        } catch (error) {
            if (error instanceof Rejection) {
                return { accepted: false, law: error.law, line: error.line, message: error.message };
            }
            throw error;
        }
    }

    return { accepted: true };
}

// Checks each function body once, against its signature. A call uses only the signature.
export function checkProgram(program: Program): Verdict {
    const types = checkTypes(program);
    if (!types.ok) {
        return { accepted: false, law: "types", line: types.line, message: types.message };
    }
    if (program.explicitFrees) {
        throw new UnsupportedError("explicit frees");
    }
    for (const declaration of [...program.functions, null]) {
        const graph = buildOperations(declaration?.body ?? program.body, declaration, types);
        const verdict = checkBody(graph, createEntryState(declaration, types), types);
        if (!verdict.accepted) {
            return verdict;
        }
    }

    return { accepted: true };
}
