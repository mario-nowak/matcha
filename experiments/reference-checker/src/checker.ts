import { getRootName, type Expression, type Place, type Program, type Statement, type Type } from "./ast.ts";
import { checkTypes, type NameInfo } from "./types.ts";

export type Rule = "type" | "R2" | "R3" | "R4" | "R8" | "R9" | "R10";

export type CheckResult = { accepted: true } | { accepted: false; rule: Rule; line: number; message: string };

type LoanKind = "shared" | "unique";
type Loan = { kind: LoanKind; cell: string };
// A name that holds a reference: where it may point, the loans it holds, and the holders it was reached through.
type Holder = { targets: Set<string>; loans: Loan[]; parents: Set<string> };
// The state before a node, merged over every path that reaches it. Holders are never removed: a freed or moved
// holder is simply never in use again, and keeping it lets the first pass record reads that the second pass rejects.
type State = { holders: Map<string, Holder>; consumed: Set<string> };

type SimpleStatement = Extract<Statement, { kind: "declare" | "assign" }>;
type Node =
    | { kind: "statement"; statement: SimpleStatement; line: number; successors: number[] }
    | { kind: "free"; names: string[]; line: number; successors: number[] }
    | { kind: "junction"; line: number; successors: number[] };

type Mode = "propagate" | "record" | "check";
type ResolvedPlace = { cells: Set<string>; via: Set<string>; holders: string[] };
type CheckContext = { inUseBase: Set<string>; pendingUses: string[]; findNextUseLine: (holder: string) => number };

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

function getDefinedName(node: Node): string | null {
    if (node.kind !== "statement") {
        return null;
    }
    const statement = node.statement;
    if (statement.kind === "declare") {
        return statement.name;
    }

    return statement.target.kind === "name" ? statement.target.name : null;
}

// Runs one node on a copy of its state. "propagate" computes the state after the node, "record" lists the values
// the node reads in evaluation order, and "check" applies the rules.
function executeNode(names: Map<string, NameInfo>, node: Node, inState: State, mode: Mode, recordedUses: string[], context: CheckContext | null): State {
    const state = cloneState(inState);
    const isChecking = mode === "check";
    const line = node.line;
    let inUse = new Set<string>();

    // R7: a holder in use keeps every place it points into in use.
    const computeNamesInUse = (): Set<string> => {
        const result = new Set<string>([...(context?.inUseBase ?? []), ...(context?.pendingUses ?? [])]);
        let changed = true;
        while (changed) {
            changed = false;
            for (const name of [...result]) {
                for (const loan of state.holders.get(name)?.loans ?? []) {
                    if (!result.has(loan.cell)) {
                        result.add(loan.cell);
                        changed = true;
                    }
                }
            }
        }

        return result;
    };
    if (isChecking) {
        inUse = computeNamesInUse();
    }

    const markUse = (name: string): void => {
        recordedUses.push(name);
        if (!context) {
            return;
        }
        const position = context.pendingUses.indexOf(name);
        if (position >= 0) {
            context.pendingUses.splice(position, 1);
        }
        inUse = computeNamesInUse();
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
        for (const [holderName, holder] of state.holders) {
            if (!inUse.has(holderName) || exempt.has(holderName)) {
                continue;
            }
            for (const loan of holder.loans) {
                if (loan.cell !== cell) {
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
        if (inner.kind !== "reference") {
            throw new Error("internal: dereference of a non-reference");
        }

        return inner.target;
    };

    // R2: every reference on the path to a written place must be a write reference.
    const isWritablePath = (place: Place): boolean => {
        if (place.kind === "name") {
            return true;
        }
        const innerType = getPlaceType(place.of);

        return innerType.kind === "reference" && innerType.access === "write" && isWritablePath(place.of);
    };

    const isWritablePlace = (place: Place): boolean => (place.kind === "name" ? (names.get(place.name) as NameInfo).mutable : isWritablePath(place));

    // R13: every reference on the path is accessed with the mode of the final operation.
    // Following a reference reads the value of the name that holds it, so it is a use of that name.
    const resolvePlace = (place: Place, accessMode: "read" | "write"): ResolvedPlace => {
        if (place.kind === "name") {
            return { cells: new Set([place.name]), via: new Set(), holders: [] };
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

    const combineHolders = (cells: Set<string>): Holder => {
        let combined: Holder | null = null;
        for (const cell of cells) {
            const holder = state.holders.get(cell) as Holder;
            combined = combined ? mergeHolders(combined, holder) : cloneHolder(holder);
        }

        return combined as Holder;
    };

    // Returns the holder data of the value, if the value is a reference.
    const evaluateExpression = (expression: Expression): Holder | null => {
        switch (expression.kind) {
            case "literal":
                return null;
            case "add":
                evaluateExpression(expression.left);
                evaluateExpression(expression.right);
                return null;
            case "place": {
                requireNotConsumed(expression.place);
                const type = getPlaceType(expression.place);
                // R8: a move ends the source, so it counts as a write.
                const isMove = type.kind === "reference" && type.access === "write";
                const accessMode = isMove ? "write" : "read";
                const resolved = resolvePlace(expression.place, accessMode);
                for (const cell of resolved.cells) {
                    markUse(cell);
                    accessCell(cell, accessMode, resolved.via);
                }
                if (type.kind !== "reference") {
                    return null;
                }
                const copy = combineHolders(resolved.cells);
                if (isMove) {
                    if (expression.place.kind !== "name") {
                        reject("R3", "a write reference cannot be moved out of a place behind a reference");
                    } else {
                        state.consumed.add(expression.place.name);
                    }
                }

                return copy;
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

                return { targets: new Set(resolved.cells), loans, parents: new Set(resolved.holders) };
            }
        }
    };

    if (node.kind === "junction") {
        return state;
    }
    if (node.kind === "free") {
        // R1, R10: a place cannot be freed while a reference into it is still in use.
        if (isChecking && context) {
            for (const freedName of node.names) {
                for (const [holderName, holder] of state.holders) {
                    if (node.names.includes(holderName) || !inUse.has(holderName) || !holder.loans.some((loan) => loan.cell === freedName)) {
                        continue;
                    }
                    throw new Rejection("R10", context.findNextUseLine(holderName), `'${holderName}' points into '${freedName}', which is freed at the end of its block`);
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
    if (statement.kind === "declare") {
        state.consumed.delete(statement.name);
        if (value) {
            state.holders.set(statement.name, value);
        } else {
            state.holders.delete(statement.name);
        }

        return state;
    }
    const target = statement.target;
    if (target.kind === "name") {
        if (!(names.get(target.name) as NameInfo).mutable) {
            reject("R2", `'${target.name}' is a val and cannot be assigned`);
        }
        accessCell(target.name, "write", new Set());
        // R11: the assignment replaces the arrows of the old value. R4: it also revives a moved name.
        state.consumed.delete(target.name);
        if (value) {
            state.holders.set(target.name, value);
        } else {
            state.holders.delete(target.name);
        }

        return state;
    }
    requireNotConsumed(target);
    if (!isWritablePlace(target)) {
        reject("R2", "writing through a reference needs write references only");
    }
    const resolved = resolvePlace(target, "write");
    for (const cell of resolved.cells) {
        accessCell(cell, "write", resolved.via);
    }
    if (value) {
        // With one possible target, the write replaces its value. With several, any of them may hold the new value.
        for (const cell of resolved.cells) {
            const existing = state.holders.get(cell);
            state.holders.set(cell, resolved.cells.size === 1 || !existing ? cloneHolder(value) : mergeHolders(existing, value));
        }
    }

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
    const names = typeResult.names;
    const { nodes, entry } = buildGraph(program);

    const inStates: (State | undefined)[] = nodes.map(() => undefined);
    inStates[entry] = { holders: new Map(), consumed: new Set() };
    const worklist = [entry];
    while (worklist.length > 0) {
        const index = worklist.pop() as number;
        const node = nodes[index] as Node;
        const outState = executeNode(names, node, inStates[index] as State, "propagate", [], null);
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
            executeNode(names, node, inState, "record", uses, null);
        }

        return uses;
    });
    const useSets = usesByNode.map((uses) => new Set(uses));
    const definedNames = nodes.map(getDefinedName);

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
                if (name !== definedNames[index]) {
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
            if (definedNames[index] !== holder) {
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
            const inUseBase = new Set([...(liveOut[index] as Set<string>)].filter((name) => name !== definedNames[index]));
            const context: CheckContext = {
                inUseBase,
                pendingUses: [...(usesByNode[index] as string[])],
                findNextUseLine: (holder) => findNextUseLine(index, holder),
            };
            executeNode(names, nodes[index] as Node, inState, "check", [], context);
        }
    } catch (error) {
        if (error instanceof Rejection) {
            return { accepted: false, rule: error.rule, line: error.line, message: error.message };
        }
        throw error;
    }

    return { accepted: true };
}
