import type { Access, Program } from "../ast.ts";
import { checkTypes, listReferencePaths, type NameInfo } from "../types.ts";
import { buildOperations, getPathType, UnsupportedError, type Graph, type Operation, type Path, type Step, type TypeInfo } from "./operations.ts";

// The checker for the core of the model in docs/feature-designs/value-semantics/path-model.md.
// It covers numbers, structures, references, branches, loops and blocks. Other programs throw an `UnsupportedError`.

// The general rule that a program breaks.
export type Law = "types" | "L1 exclusive writer" | "L2 stable reader" | "L3 no dangling" | "L4 write permission" | "L5 one owner";
export type Verdict = { accepted: true } | { accepted: false; law: Law; line: number; message: string };

// A lock on a place, for as long as a value that carries it is in use. Each `borrow` operation in the graph makes one lock.
type Lock = { access: Access; place: Path };
// What the checker knows about a reference: where it may point, and the locks it carries.
type Reference = { targets: Set<string>; locks: Set<number> };
// Every part of a state is a possible fact: it holds on some path to this point. So a merge is always a union.
type State = {
    // The references in memory, by the place that holds them. A key such as `pair.first` has no `*` step.
    references: Map<string, Reference>;
    // The locks whose path still names the place that was locked. A new value for `w` retires the lock on `w.*`.
    current: Set<number>;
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

// Puts a value into a place. With several possible places, each of them may also keep its old value.
function writeReferences(state: State, cells: Set<string>, value: Map<string, Reference>): void {
    for (const cell of cells) {
        if (cells.size === 1) {
            removeReferences(state, cell);
        }
        for (const [relative, reference] of value) {
            addReference(state.references, `${cell}${relative}`, reference);
        }
    }
}

// The places in memory that a path may name. Each `*` step goes to the targets of the references before it.
// `followed` lists the references on the way, one set for each `*` step.
function resolvePath(state: State, path: Path): { cells: Set<string>; followed: Reference[][] } {
    let cells = new Set([path[0] as string]);
    const followed: Reference[][] = [];
    for (const step of path.slice(1)) {
        if (step !== "*") {
            cells = new Set([...cells].map((cell) => `${cell}.${step}`));
            continue;
        }
        const references = [...cells].flatMap((cell) => state.references.get(cell) ?? []);
        followed.push(references);
        cells = new Set(references.flatMap((reference) => [...reference.targets]));
    }

    return { cells, followed };
}

// The locks that a new reference to `path` needs besides its own: those of the references it was reached through.
// Behind a read reference the search ends, because the reference there could also have been copied out first.
function collectFollowedLocks(followed: Reference[][], path: Path, types: TypeInfo): Set<number> {
    const locks = new Set<number>();
    const starPositions = path.flatMap((step, index) => (step === "*" ? [index] : []));
    for (let index = starPositions.length - 1; index >= 0; index -= 1) {
        (followed[index] as Reference[]).forEach((reference) => addAll(locks, reference.locks));
        const holderType = getPathType(path.slice(0, starPositions[index]), types);
        if (holderType.kind === "reference" && holderType.access === "read") {
            break;
        }
    }

    return locks;
}

// Computes the state after an operation. `id` is the lock that a `borrow` makes.
function applyOperation(before: State, operation: Operation, id: number, locks: Map<number, Lock>, types: TypeInfo): State {
    const state = cloneState(before);
    // After a new value for `w`, the path `w.*` names another place, so the locks on it end. The value that carries such a
    // lock also carries the locks of the old `w`, and those protect the old place.
    const retireLocks = (place: Path): void => {
        for (const lock of [...state.current]) {
            if (isPrefix(place, (locks.get(lock) as Lock).place)) {
                state.current.delete(lock);
            }
        }
    };
    switch (operation.kind) {
        case "junction":
            break;
        case "borrow": {
            const { cells, followed } = resolvePath(state, operation.place);
            const reference: Reference = { targets: cells, locks: new Set([id, ...collectFollowedLocks(followed, operation.place, types)]) };
            writeReferences(state, new Set([formatPath(operation.into)]), new Map([["", reference]]));
            state.current.add(id);
            break;
        }
        case "copy":
        case "move": {
            const value = readReferences(state, resolvePath(state, operation.place).cells);
            writeReferences(state, new Set([formatPath(operation.into)]), value);
            if (operation.kind === "move") {
                removeReferences(state, formatPath(operation.place));
                state.moved.add(operation.place[0] as string);
            }
            break;
        }
        case "store": {
            const source = formatPath(operation.from);
            const value = readReferences(state, new Set([source]));
            const { cells } = resolvePath(state, operation.place);
            removeReferences(state, source);
            retireLocks(operation.place);
            writeReferences(state, cells, value);
            if (operation.place.length === 1) {
                state.moved.delete(operation.place[0] as string);
            }
            break;
        }
        case "end":
            for (const name of operation.names) {
                retireLocks([name]);
                removeReferences(state, name);
                state.moved.delete(name);
            }
            break;
    }

    return state;
}

// Computes the state before every step, merged over all paths that reach it. The facts only grow, so this ends.
function computeStates({ steps, entry }: Graph, locks: Map<number, Lock>, types: TypeInfo): Map<number, State> {
    const states = new Map<number, State>([[entry, { references: new Map(), current: new Set(), moved: new Set() }]]);
    const pending = [entry];
    while (pending.length > 0) {
        const index = pending.pop() as number;
        const step = steps[index] as Step;
        const after = applyOperation(states.get(index) as State, step.operation, index, locks, types);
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

// The part of a path before its first `*`: the name or field that holds the first reference on the way.
function getHolder(path: Path): string | null {
    const star = path.indexOf("*");

    return star < 0 ? null : formatPath(path.slice(0, star));
}

// The references that an operation reads, as names and fields. Everything behind them follows from the state.
// A borrow hands out the references inside its place: `*w` lets the new reference follow `w`. So it counts as a read of `w`.
function listUses(operation: Operation, types: TypeInfo): string[] {
    if (operation.kind === "junction" || operation.kind === "end") {
        return [];
    }
    const listInside = (cell: string): string[] => listReferencePaths(getPathType(operation.place, types), types.structures).map((relative) => (relative === "" ? cell : `${cell}.${relative}`));
    const holder = getHolder(operation.place);
    const uses = holder === null ? [] : [holder];
    if (operation.kind === "store") {
        uses.push(...listInside(formatPath(operation.from)));
    } else if (holder === null) {
        uses.push(...listInside(formatPath(operation.place)));
    }

    return uses;
}

// The names and fields whose old value is gone after the operation.
function listReplaced(operation: Operation): string[] {
    switch (operation.kind) {
        case "junction":
            return [];
        case "end":
            return operation.names;
        case "store":
            return getHolder(operation.place) === null ? [formatPath(operation.place)] : [];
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
function listActiveLocks(state: State, used: Set<string>): number[] {
    const reached = new Set<string>();
    const pending = [...used];
    const active = new Set<number>();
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
    const holders = place.flatMap((step, index) => (step === "*" ? [getPathType(place.slice(0, index), types)] : []));
    if (holders.length === 0) {
        return (types.names.get(place[0] as string) as NameInfo).mutable;
    }

    return holders.every((holder) => holder.kind === "reference" && holder.access === "write");
}

// Checks one operation against the five general rules.
function checkOperation({ operation, line }: Step, state: State, used: Set<string>, locks: Map<number, Lock>, types: TypeInfo): void {
    const active = listActiveLocks(state, used).map((lock) => locks.get(lock) as Lock);
    // L1 and L2. `reach`: "place" covers only the memory of the place. "behind" also covers everything behind its references.
    const checkAccess = (place: Path, access: Access, reach: "place" | "behind"): void => {
        for (const lock of active) {
            const isBehind = lock.place.slice(place.length).includes("*");
            const isTouched = isPrefix(lock.place, place) || (isPrefix(place, lock.place) && (reach === "behind" || !isBehind));
            if (!isTouched || (lock.access === "read" && access === "read")) {
                continue;
            }
            const law: Law = lock.access === "write" ? "L1 exclusive writer" : "L2 stable reader";
            throw new Rejection(law, line, `'${formatPath(place)}' is ${access === "read" ? "read" : "written"}, but a ${lock.access} reference to '${formatPath(lock.place)}' is still in use`);
        }
    };
    if (operation.kind === "junction") {
        return;
    }
    if (operation.kind === "end") {
        const dangling = active.find((lock) => operation.names.includes(lock.place[0] as string) && !lock.place.includes("*"));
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
    const isWrite = operation.kind === "store" ? !operation.isNew : operation.kind === "borrow" && operation.access === "write";
    if (isWrite && !isWritable(place, types)) {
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

export function checkProgram(program: Program): Verdict {
    const typeResult = checkTypes(program);
    if (!typeResult.ok) {
        return { accepted: false, law: "types", line: typeResult.line, message: typeResult.message };
    }
    if (program.explicitFrees || program.functions.length > 0) {
        throw new UnsupportedError("explicit frees and functions");
    }
    const graph = buildOperations(program.body, typeResult);
    const locks = new Map<number, Lock>();
    for (const [index, { operation }] of graph.steps.entries()) {
        if (operation.kind === "borrow") {
            locks.set(index, { access: operation.access, place: operation.place });
        }
    }
    const states = computeStates(graph, locks, typeResult);
    const used = computeUsed(graph, typeResult);
    // The graph is built from the end to the start, so the last step comes first in the program.
    for (const index of [...states.keys()].sort((left, right) => right - left)) {
        try {
            checkOperation(graph.steps[index] as Step, states.get(index) as State, used[index] as Set<string>, locks, typeResult);
        } catch (error) {
            if (error instanceof Rejection) {
                return { accepted: false, law: error.law, line: error.line, message: error.message };
            }
            throw error;
        }
    }

    return { accepted: true };
}
