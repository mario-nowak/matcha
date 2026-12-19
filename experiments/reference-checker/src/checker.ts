import { getRootName, type Expression, type Place, type Program, type Statement, type Type } from "./ast.ts";
import { checkTypes, getFieldType, isMovingType, type NameInfo, type Structures } from "./types.ts";

export type Rule = "type" | "R2" | "R3" | "R4" | "R8" | "R9" | "R10";

export type CheckResult = { accepted: true } | { accepted: false; rule: Rule; line: number; message: string };

type LoanKind = "shared" | "unique";
type Loan = { kind: LoanKind; cell: string };
// A name that holds a reference: where it may point, the loans it holds, and the holders it was reached through.
type Holder = { targets: Set<string>; loans: Loan[]; parents: Set<string> };
// The state before a node, merged over every path that reaches it. Holders are never removed: a freed or moved
// holder is simply never in use again, and keeping it lets the first pass record reads that the second pass rejects.
type State = { holders: Map<string, Holder>; consumed: Set<string> };
// The references inside a value, by path relative to the value. "" is the value itself.
type Value = Map<string, Holder>;

type SimpleStatement = Extract<Statement, { kind: "declare" | "assign" }>;
type Node =
    | { kind: "statement"; statement: SimpleStatement; line: number; successors: number[] }
    | { kind: "free"; names: string[]; line: number; successors: number[] }
    | { kind: "junction"; line: number; successors: number[] };

type Mode = "propagate" | "record" | "check";
type ResolvedPlace = { cells: Set<string>; via: Set<string>; holders: string[] };
type CheckContext = { inUseBase: Set<string>; pendingUses: string[]; findNextUseLine: (holder: string) => number };

// Places are paths such as `line.from.x`. A path contains every longer path that starts with it.
function isWithin(path: string, container: string): boolean {
    return path === container || path.startsWith(`${container}.`);
}

// R12: two places overlap if one contains the other.
function isOverlapping(left: string, right: string): boolean {
    return isWithin(left, right) || isWithin(right, left);
}

// An assignment to `line.from` replaces the old values of `line.from` and everything inside it.
function isReplacedBy(path: string, definedPath: string | null): boolean {
    return definedPath !== null && isWithin(path, definedPath);
}

function getRoot(path: string): string {
    return path.split(".")[0] as string;
}

function hasDereference(place: Place): boolean {
    return place.kind === "dereference" || (place.kind === "field" && hasDereference(place.of));
}

function formatPath(place: Place): string {
    switch (place.kind) {
        case "name":
            return place.name;
        case "field":
            return `${formatPath(place.of)}.${place.field}`;
        case "dereference":
            throw new Error("internal: a path cannot contain a dereference");
    }
}

class Rejection extends Error {
    constructor(
        readonly rule: Rule,
        readonly line: number,
        message: string,
    ) {
        super(message);
    }
}

function buildGraph(program: Program): { nodes: Node[]; entry: number } {
    const nodes: Node[] = [];
    const addNode = (node: Node): number => {
        nodes.push(node);

        return nodes.length - 1;
    };
    const exit = addNode({ kind: "junction", line: 0, successors: [] });

    const buildSequence = (statements: Statement[], next: number): number => {
        let current = next;
        for (let index = statements.length - 1; index >= 0; index -= 1) {
            current = buildStatement(statements[index] as Statement, current);
        }

        return current;
    };
    // R1: names declared directly in a scope are freed at its end.
    const buildScope = (statements: Statement[], endLine: number, next: number): number => {
        const names = statements.flatMap((statement) => (statement.kind === "declare" ? [statement.name] : []));
        const free = addNode({ kind: "free", names, line: endLine, successors: [next] });

        return buildSequence(statements, free);
    };
    const buildStatement = (statement: Statement, next: number): number => {
        switch (statement.kind) {
            case "declare":
            case "assign":
                return addNode({ kind: "statement", statement, line: statement.line, successors: [next] });
            case "block":
                return buildScope(statement.body, statement.endLine, next);
            case "if": {
                const thenEntry = buildScope(statement.then, statement.thenEndLine, next);
                const otherwiseEntry = statement.otherwise ? buildScope(statement.otherwise, statement.otherwiseEndLine, next) : next;

                return addNode({ kind: "junction", line: statement.line, successors: [thenEntry, otherwiseEntry] });
            }
            case "while": {
                const head = addNode({ kind: "junction", line: statement.line, successors: [] });
                const bodyEntry = buildScope(statement.body, statement.endLine, head);
                (nodes[head] as Node).successors = [bodyEntry, next];

                return head;
            }
        }
    };

    return { nodes, entry: buildSequence(program.body, exit) };
}

function cloneHolder(holder: Holder): Holder {
    return { targets: new Set(holder.targets), loans: holder.loans.map((loan) => ({ ...loan })), parents: new Set(holder.parents) };
}

function cloneState(state: State): State {
    return { holders: new Map([...state.holders].map(([name, holder]) => [name, cloneHolder(holder)])), consumed: new Set(state.consumed) };
}

function mergeHolders(left: Holder, right: Holder): Holder {
    const loans = [...left.loans];
    for (const loan of right.loans) {
        if (!loans.some((existing) => existing.kind === loan.kind && existing.cell === loan.cell)) {
            loans.push({ ...loan });
        }
    }

    return { targets: new Set([...left.targets, ...right.targets]), loans, parents: new Set([...left.parents, ...right.parents]) };
}

function mergeStates(left: State, right: State): State {
    const holders = new Map<string, Holder>();
    for (const name of new Set([...left.holders.keys(), ...right.holders.keys()])) {
        const leftHolder = left.holders.get(name);
        const rightHolder = right.holders.get(name);
        holders.set(name, leftHolder && rightHolder ? mergeHolders(leftHolder, rightHolder) : cloneHolder((leftHolder ?? rightHolder) as Holder));
    }

    return { holders, consumed: new Set([...left.consumed, ...right.consumed]) };
}

function describeState(state: State): string {
    const holders = [...state.holders]
        .sort(([left], [right]) => left.localeCompare(right))
        .map(([name, holder]) => {
            const loans = holder.loans.map((loan) => `${loan.kind}:${loan.cell}`).sort();

            return `${name}>${[...holder.targets].sort().join(",")}|${loans.join(",")}|${[...holder.parents].sort().join(",")}`;
        });

    return `${holders.join(";")}#${[...state.consumed].sort().join(",")}`;
}

// The path whose old value a node replaces for sure, if any.
function getDefinedPath(node: Node): string | null {
    if (node.kind !== "statement") {
        return null;
    }
    const statement = node.statement;
    if (statement.kind === "declare") {
        return statement.name;
    }

    return hasDereference(statement.target) ? null : formatPath(statement.target);
}

// Runs one node on a copy of its state. "propagate" computes the state after the node, "record" lists the values
// the node reads in evaluation order, and "check" applies the rules.
function executeNode(names: Map<string, NameInfo>, structures: Structures, node: Node, inState: State, mode: Mode, recordedUses: string[], context: CheckContext | null): State {
    const state = cloneState(inState);
    const isChecking = mode === "check";
    const line = node.line;
    let inUse = new Set<string>();
    // R19: references inside a value under construction belong to no name yet. They are in use until the statement ends.
    const temporaries: Holder[] = [];

    // R7: a place in use keeps every holder inside it in use, and a holder in use keeps every place it points into in use.
    const computeNamesInUse = (): Set<string> => {
        const temporaryCells = temporaries.flatMap((holder) => holder.loans.map((loan) => loan.cell));
        const result = new Set<string>([...(context?.inUseBase ?? []), ...(context?.pendingUses ?? []), ...temporaryCells]);
        let changed = true;
        while (changed) {
            changed = false;
            for (const [key, holder] of state.holders) {
                if (!result.has(key) && [...result].some((path) => isWithin(key, path))) {
                    result.add(key);
                    changed = true;
                }
                if (!result.has(key)) {
                    continue;
                }
                for (const loan of holder.loans) {
                    if (!result.has(loan.cell)) {
                        result.add(loan.cell);
                        changed = true;
                    }
                }
            }
        }

        return result;
    };

    const listHoldersWithin = (path: string): string[] => [...state.holders.keys()].filter((key) => isWithin(key, path));
    if (isChecking) {
        inUse = computeNamesInUse();
    }

    // Reading a value reads every reference inside it too.
    const markUse = (path: string): void => {
        const used = [path, ...listHoldersWithin(path).filter((key) => key !== path)];
        recordedUses.push(...used);
        if (!context) {
            return;
        }
        for (const usedPath of used) {
            const position = context.pendingUses.indexOf(usedPath);
            if (position >= 0) {
                context.pendingUses.splice(position, 1);
            }
        }
        inUse = computeNamesInUse();
    };

    const holdTemporary = (holder: Holder): void => {
        temporaries.push(holder);
        if (isChecking) {
            inUse = computeNamesInUse();
        }
    };

    const reject = (rule: Rule, message: string): void => {
        if (isChecking) {
            throw new Rejection(rule, line, message);
        }
    };

    const collectAncestors = (holderNames: Set<string>): Set<string> => {
        const ancestors = new Set<string>();
        const pending = [...holderNames].flatMap((name) => [...(state.holders.get(name)?.parents ?? [])]);
        while (pending.length > 0) {
            const parent = pending.pop() as string;
            if (!ancestors.has(parent)) {
                ancestors.add(parent);
                pending.push(...(state.holders.get(parent)?.parents ?? []));
            }
        }

        return ancestors;
    };

    // R8, R9, R12: an access conflicts with a loan on the same cell held by another holder that is in use.
    // The accessing holders and every holder they were reached through are exempt.
    const accessCell = (cell: string, accessMode: "read" | "write", via: Set<string>): void => {
        if (!isChecking) {
            return;
        }
        const exempt = new Set([...via, ...collectAncestors(via)]);
        for (const temporary of temporaries) {
            for (const loan of temporary.loans) {
                if (!isOverlapping(loan.cell, cell)) {
                    continue;
                }
                if (loan.kind === "unique") {
                    throw new Rejection("R9", line, `'${cell}' is used while a write reference into it is still being built into a value`);
                }
                if (accessMode === "write") {
                    throw new Rejection("R8", line, `'${cell}' is written while a read reference into it is still being built into a value`);
                }
            }
        }
        for (const [holderName, holder] of state.holders) {
            if (!inUse.has(holderName) || exempt.has(holderName)) {
                continue;
            }
            for (const loan of holder.loans) {
                if (!isOverlapping(loan.cell, cell)) {
                    continue;
                }
                if (loan.kind === "unique") {
                    throw new Rejection("R9", line, `'${cell}' is used while the write reference '${holderName}' into it is still in use`);
                }
                if (accessMode === "write") {
                    throw new Rejection("R8", line, `'${cell}' is written while the read reference '${holderName}' into it is still in use`);
                }
            }
        }
    };

    const requireNotConsumed = (place: Place): void => {
        const root = getRootName(place);
        if (state.consumed.has(root)) {
            reject("R4", `'${root}' may have been moved and is used again`);
        }
    };

    const getPlaceType = (place: Place): Type => {
        if (place.kind === "name") {
            return (names.get(place.name) as NameInfo).type;
        }
        const inner = getPlaceType(place.of);
        if (place.kind === "field") {
            return getFieldType(inner, place.field, structures) as Type;
        }
        if (inner.kind !== "reference") {
            throw new Error("internal: dereference of a non-reference");
        }

        return inner.target;
    };

    // R2: every reference on the path to a written place must be a write reference.
    // A field of a val is frozen too, unless it is reached through a write reference.
    const isWritablePath = (place: Place): boolean => {
        if (place.kind === "name") {
            return true;
        }
        if (place.kind === "field") {
            return isWritablePath(place.of);
        }
        const innerType = getPlaceType(place.of);

        return innerType.kind === "reference" && innerType.access === "write" && isWritablePath(place.of);
    };

    const isWritablePlace = (place: Place): boolean => {
        if (place.kind === "name") {
            return (names.get(place.name) as NameInfo).mutable;
        }

        return place.kind === "field" ? isWritablePlace(place.of) : isWritablePath(place);
    };

    // R13: every reference on the path is accessed with the mode of the final operation.
    // Following a reference reads the value of the name that holds it, so it is a use of that name.
    const resolvePlace = (place: Place, accessMode: "read" | "write"): ResolvedPlace => {
        if (place.kind === "name") {
            return { cells: new Set([place.name]), via: new Set(), holders: [] };
        }
        if (place.kind === "field") {
            const inner = resolvePlace(place.of, accessMode);

            return { ...inner, cells: new Set([...inner.cells].map((cell) => `${cell}.${place.field}`)) };
        }
        const inner = resolvePlace(place.of, accessMode);
        const targets = new Set<string>();
        for (const cell of inner.cells) {
            markUse(cell);
            accessCell(cell, accessMode, inner.via);
            const holder = state.holders.get(cell);
            if (!holder) {
                throw new Error(`internal: '${cell}' holds no reference`);
            }
            for (const target of holder.targets) {
                targets.add(target);
            }
        }

        return { cells: targets, via: inner.cells, holders: [...inner.holders, ...inner.cells] };
    };

    const mergeIntoValue = (value: Value, path: string, holder: Holder): void => {
        const existing = value.get(path);
        value.set(path, existing ? mergeHolders(existing, holder) : cloneHolder(holder));
    };

    const readValue = (cells: Set<string>): Value => {
        const value: Value = new Map();
        for (const cell of cells) {
            for (const key of listHoldersWithin(cell)) {
                mergeIntoValue(value, key === cell ? "" : key.slice(cell.length + 1), state.holders.get(key) as Holder);
            }
        }

        return value;
    };

    // R11: with one possible target, a store replaces the old references there. With several, any of them may hold the new value.
    const storeValue = (cells: Set<string>, value: Value): void => {
        for (const cell of cells) {
            if (cells.size === 1) {
                for (const key of listHoldersWithin(cell)) {
                    state.holders.delete(key);
                }
            }
            for (const [relative, holder] of value) {
                const key = relative === "" ? cell : `${cell}.${relative}`;
                const existing = state.holders.get(key);
                state.holders.set(key, cells.size === 1 || !existing ? cloneHolder(holder) : mergeHolders(existing, holder));
            }
        }
    };

    // Returns the references inside the value.
    const evaluateExpression = (expression: Expression): Value => {
        switch (expression.kind) {
            case "literal":
                return new Map();
            case "add":
                evaluateExpression(expression.left);
                evaluateExpression(expression.right);
                return new Map();
            case "structure": {
                const value: Value = new Map();
                for (const field of expression.fields) {
                    for (const [relative, holder] of evaluateExpression(field.value)) {
                        mergeIntoValue(value, relative === "" ? field.name : `${field.name}.${relative}`, holder);
                        holdTemporary(holder);
                    }
                }

                return value;
            }
            case "place": {
                requireNotConsumed(expression.place);
                // R3, R8: a moving value is moved, and a move ends the source, so it counts as a write.
                const isMove = isMovingType(getPlaceType(expression.place), structures);
                const accessMode = isMove ? "write" : "read";
                const resolved = resolvePlace(expression.place, accessMode);
                for (const cell of resolved.cells) {
                    markUse(cell);
                    accessCell(cell, accessMode, resolved.via);
                }
                const value = readValue(resolved.cells);
                if (isMove) {
                    if (expression.place.kind !== "name") {
                        reject("R3", "a moving value cannot be moved out of a field or a place behind a reference");
                    } else {
                        state.consumed.add(expression.place.name);
                    }
                }

                return value;
            }
            case "borrow": {
                requireNotConsumed(expression.place);
                const accessMode = expression.access === "write" ? "write" : "read";
                if (accessMode === "write" && !isWritablePlace(expression.place)) {
                    reject("R2", "a write reference needs a var, or a place behind write references only");
                }
                const resolved = resolvePlace(expression.place, accessMode);
                for (const cell of resolved.cells) {
                    accessCell(cell, accessMode, resolved.via);
                }
                const kind: LoanKind = accessMode === "write" ? "unique" : "shared";
                const loans: Loan[] = [...resolved.cells, ...resolved.holders].map((cell) => ({ kind, cell }));

                return new Map([["", { targets: new Set(resolved.cells), loans, parents: new Set(resolved.holders) }]]);
            }
        }
    };

    if (node.kind === "junction") {
        return state;
    }
    if (node.kind === "free") {
        // R1, R10: a place cannot be freed while a reference into it is still in use.
        if (isChecking && context) {
            for (const [holderKey, holder] of state.holders) {
                if (node.names.includes(getRoot(holderKey)) || !inUse.has(holderKey)) {
                    continue;
                }
                const loan = holder.loans.find((candidate) => node.names.some((freedName) => isWithin(candidate.cell, freedName)));
                if (loan) {
                    throw new Rejection("R10", context.findNextUseLine(holderKey), `'${holderKey}' points into '${loan.cell}', which is freed at the end of its block`);
                }
            }
        }
        for (const freedName of node.names) {
            state.consumed.delete(freedName);
        }

        return state;
    }
    const statement = node.statement;
    const value = evaluateExpression(statement.value);
    for (const holder of value.values()) {
        holdTemporary(holder);
    }
    if (statement.kind === "declare") {
        state.consumed.delete(statement.name);
        storeValue(new Set([statement.name]), value);

        return state;
    }
    const target = statement.target;
    requireNotConsumed(target);
    if (!isWritablePlace(target)) {
        reject("R2", "the target is a val, a field of a val, or behind a read reference");
    }
    const resolved = resolvePlace(target, "write");
    for (const cell of resolved.cells) {
        accessCell(cell, "write", resolved.via);
    }
    if (target.kind === "name") {
        // R4: an assignment revives a moved name.
        state.consumed.delete(target.name);
    }
    storeValue(resolved.cells, value);

    return state;
}

// The checker works on a graph of steps with edges for branches and loops:
// 1. It computes the state before every step, merged over all paths, until nothing changes.
// 2. It records which values every step reads, in evaluation order, including reads through references (R6, R7).
// 3. It computes, for every step, which values are read later on some path.
// 4. It checks the rules at every step.
export function checkProgram(program: Program): CheckResult {
    const typeResult = checkTypes(program);
    if (!typeResult.ok) {
        return { accepted: false, rule: "type", line: typeResult.line, message: typeResult.message };
    }
    const { names, structures } = typeResult;
    const { nodes, entry } = buildGraph(program);

    const inStates: (State | undefined)[] = nodes.map(() => undefined);
    inStates[entry] = { holders: new Map(), consumed: new Set() };
    const worklist = [entry];
    while (worklist.length > 0) {
        const index = worklist.pop() as number;
        const node = nodes[index] as Node;
        const outState = executeNode(names, structures, node, inStates[index] as State, "propagate", [], null);
        for (const successor of node.successors) {
            const previous = inStates[successor];
            const merged = previous ? mergeStates(previous, outState) : cloneState(outState);
            if (!previous || describeState(previous) !== describeState(merged)) {
                inStates[successor] = merged;
                worklist.push(successor);
            }
        }
    }

    const usesByNode: string[][] = nodes.map((node, index) => {
        const uses: string[] = [];
        const inState = inStates[index];
        if (inState) {
            executeNode(names, structures, node, inState, "record", uses, null);
        }

        return uses;
    });
    const useSets = usesByNode.map((uses) => new Set(uses));
    const definedPaths = nodes.map(getDefinedPath);

    // R6: a value is in use after a step if some path reads it before the name is assigned again.
    const liveIn: Set<string>[] = nodes.map(() => new Set());
    const liveOut: Set<string>[] = nodes.map(() => new Set());
    let changed = true;
    while (changed) {
        changed = false;
        for (let index = nodes.length - 1; index >= 0; index -= 1) {
            const out = new Set<string>();
            for (const successor of (nodes[index] as Node).successors) {
                for (const name of liveIn[successor] as Set<string>) {
                    out.add(name);
                }
            }
            const incoming = new Set(useSets[index]);
            for (const name of out) {
                if (!isReplacedBy(name, definedPaths[index] ?? null)) {
                    incoming.add(name);
                }
            }
            if (out.size !== (liveOut[index] as Set<string>).size || incoming.size !== (liveIn[index] as Set<string>).size) {
                liveOut[index] = out;
                liveIn[index] = incoming;
                changed = true;
            }
        }
    }

    const findNextUseLine = (start: number, holder: string): number => {
        const visited = new Set<number>();
        const queue = [...(nodes[start] as Node).successors];
        while (queue.length > 0) {
            const index = queue.shift() as number;
            if (visited.has(index)) {
                continue;
            }
            visited.add(index);
            if ((useSets[index] as Set<string>).has(holder)) {
                return (nodes[index] as Node).line;
            }
            if (!isReplacedBy(holder, definedPaths[index] ?? null)) {
                queue.push(...(nodes[index] as Node).successors);
            }
        }

        return (nodes[start] as Node).line;
    };

    const order = nodes.map((_, index) => index).sort((left, right) => (nodes[left] as Node).line - (nodes[right] as Node).line || left - right);
    try {
        for (const index of order) {
            const inState = inStates[index];
            if (!inState) {
                continue;
            }
            const inUseBase = new Set([...(liveOut[index] as Set<string>)].filter((name) => !isReplacedBy(name, definedPaths[index] ?? null)));
            const context: CheckContext = {
                inUseBase,
                pendingUses: [...(usesByNode[index] as string[])],
                findNextUseLine: (holder) => findNextUseLine(index, holder),
            };
            executeNode(names, structures, nodes[index] as Node, inState, "check", [], context);
        }
    } catch (error) {
        if (error instanceof Rejection) {
            return { accepted: false, rule: error.rule, line: error.line, message: error.message };
        }
        throw error;
    }

    return { accepted: true };
}
