import { formatType, getRootName, isSameType, substituteType, type Expression, type FunctionDeclaration, type Place, type Program, type Statement, type Type } from "./ast.ts";
import { findCapturedPlaces } from "./captures.ts";
import { checkTypes, getFieldType, isMovingType, isSummarySegment, isTypedStep, listReferencePaths, maxPathSegments, mustConsume, normalizeSegments, stepType, type CaptureMode, type Functions, type NameInfo, type Structures } from "./types.ts";

export type Rule = "type" | "R2" | "R3" | "R4" | "R8" | "R9" | "R10" | "R21" | "R22" | "R33" | "R37" | "R38" | "R39" | "R40" | "R41" | "R42" | "R43" | "R44";

export type CheckResult = { accepted: true } | { accepted: false; rule: Rule; line: number; message: string };

// R52, R57: a `keep` loan only keeps a holder in use (R7). It conflicts with no access and no free. A reference holds it
// on the holders it was reached through: it does not point into them, but it keeps their loans in use. That holds for a
// call result, a closure, and a borrow in the code (`&keeper.*.count`, `items`, `match` and `for` bindings).
type LoanKind = "shared" | "unique" | "keep";
type Loan = { kind: LoanKind; cell: string };
// A name that holds a reference: where it may point, and the loans it holds.
// `parents`: every holder that the reference may have been reached through, directly or not, on some path.
// `permits`: the holders whose loans an access through the reference never breaks, on every path (R58).
// The first is a possible fact, so a merge unites it. The second is a guarantee, so a merge keeps what holds on both sides.
type Holder = { targets: Set<string>; loans: Loan[]; parents: Set<string>; permits: Set<string> };
// The state before a node, merged over every path that reaches it. Holders are never removed: a freed or moved
// holder is simply never in use again, and keeping it lets the first pass record reads that the second pass rejects.
// `owners`: the names that may still own a value that must be consumed (R37), on some path.
type State = { holders: Map<string, Holder>; consumed: Set<string>; owners: Set<string> };
// The references inside a value, by path relative to the value. "" is the value itself.
type Value = Map<string, Holder>;

type SimpleStatement = Extract<Statement, { kind: "declare" | "assign" | "expression" | "append" | "free" | "close" }>;
type DeferStatement = Extract<Statement, { kind: "defer" }>;
type ExitKind = "return" | "error";
// What an exit from a point inside a scope ends there: the names declared so far and the statements deferred so far.
// `abandoned`: the hidden list of a `drain` loop, which still owns the elements that the loop did not reach.
type ScopeFrame = { names: string[]; deferred: DeferStatement[]; abandoned: string[] };
type Node =
    | { kind: "statement"; statement: SimpleStatement; line: number; successors: number[] }
    // R41: one iteration of a `drain` loop moves an element out of the hidden list into the binding.
    | { kind: "drainBind"; hidden: string; binding: string; line: number; successors: number[] }
    // `exit`: the scope ends early, through a `return` or an error on `line` (R45).
    | { kind: "free"; names: string[]; line: number; successors: number[]; exit?: ExitKind; abandoned?: string[] }
    | { kind: "junction"; line: number; successors: number[] }
    // R45, R48: the call under `stopAt` fails. The node evaluates `expressions` up to that call, including its arguments.
    | { kind: "tryExit"; expressions: Expression[]; stopAt: Expression; line: number; successors: number[] }
    | { kind: "return"; value: Expression; line: number; successors: number[] }
    | { kind: "parameterCheck"; line: number; successors: number[] };

// What a node needs to know beyond its state. `declaration` is the function whose body is checked, if any.
// `captures` is set while a closure body is checked: the outer names that its captured places start at (R53).
// `capturedCells` are the cells of the captured places in the body, such as `counter.*` or `boxed.box`.
// `arenaSites` has the type of every new place in an arena: `#<id>` for a `create` site, `#c<id>` for a call with a `new` arrow.
type Environment = {
    names: Map<string, NameInfo>;
    structures: Structures;
    functions: Functions;
    arenaSites: Map<string, Type>;
    explicitFrees: boolean;
    declaration: FunctionDeclaration | null;
    captures?: Set<string>;
    capturedCells?: string[];
};

type Mode = "propagate" | "record" | "check";
type ResolvedPlace = { cells: Set<string>; via: Set<string>; holders: string[] };
type CheckContext = { inUseBase: Set<string>; pendingUses: string[]; findNextUseLine: (holder: string) => number };

// Places are paths such as `line.from.x`. A path contains every longer path that starts with it.
function isWithin(path: string, container: string): boolean {
    return path === container || path.startsWith(`${container}.`);
}

// Inside a value means reachable through fields only, without following a reference. `point.*.x` is not inside `point`.
// R54: the summary `**` follows references too. The inline summaries `box**` and `_**` stay inside the value.
function isWithinInline(path: string, container: string): boolean {
    return isWithin(path, container) && !path.slice(container.length).split(".").some((segment) => segment === "*" || segment === "**");
}

// R12: two places overlap if one contains the other.
function isOverlapping(left: string, right: string): boolean {
    return isWithin(left, right) || isWithin(right, left);
}

// An assignment to `line.from` replaces the old values of `line.from` and everything inside it.
function isReplacedBy(path: string, definedPath: string | null): boolean {
    return definedPath !== null && isWithinInline(path, definedPath);
}

// R54: where a value of a recursive type holds another value of its type in its own memory, a path inside it can end in
// a summary that is a prefix of the path, such as `tree.Branch.box**` for `tree.Branch.box**.left`. `route` is the way
// from the path to the summary again, such as `Branch.box**`. The value at the path holds every value of the summary.
type Reentry = { summary: string; route: string };
type PathTools = { normalizePath: (path: string) => string; listReentries: (path: string) => Reentry[]; getPathType: (path: string) => Type; overlaps: Overlaps };

const pathTools = new WeakMap<Map<string, NameInfo>, PathTools>();

function getPathTools(environment: Pick<Environment, "names" | "structures" | "arenaSites">): PathTools {
    const existing = pathTools.get(environment.names);
    if (existing) {
        return existing;
    }
    const { names, structures, arenaSites } = environment;
    const normalized = new Map<string, string>();
    const reentries = new Map<string, Reentry[]>();
    const getPathType = (path: string): Type => {
        const [root, ...segments] = path.split(".");
        let type = (names.get(root as string) as NameInfo).type;
        for (const segment of segments) {
            type = stepType(type, segment, structures, arenaSites);
        }

        return type;
    };
    // R54: the one name of a place, with every recursion summarized. See `normalizeSegments`.
    const normalizePath = (path: string): string => {
        const cached = normalized.get(path);
        if (cached !== undefined) {
            return cached;
        }
        const [root, ...segments] = path.split(".");
        const info = names.get(root as string);
        const result = info ? [root as string, ...normalizeSegments(info.type, segments, structures, arenaSites)].join(".") : path;
        normalized.set(path, result);

        return result;
    };
    // R54: the summaries on the path that the value at the path holds again, through boxes and lists inside it.
    const listReentries = (cell: string): Reentry[] => {
        const cached = reentries.get(cell);
        if (cached !== undefined) {
            return cached;
        }
        const result: Reentry[] = [];
        if (cell.split(".").some(isSummarySegment)) {
            const visited = new Set<string>([cell]);
            const visit = (path: string, type: Type): void => {
                const steps = type.kind === "box" ? ["box"] : type.kind === "list" ? ["_"] : type.kind === "structure" ? (structures.get(type.name)?.fields ?? []).map((field) => field.name) : [];
                for (const step of steps) {
                    const next = normalizePath(`${path}.${step}`);
                    if (isWithin(cell, next)) {
                        const relative = path === cell ? "" : path.slice(cell.length + 1);
                        result.push({ summary: next, route: relative === "" ? `${step}**` : `${relative}.${step}**` });
                    } else if (!visited.has(next)) {
                        visited.add(next);
                        visit(next, getPathType(next));
                    }
                }
            };
            visit(cell, getPathType(cell));
        }
        reentries.set(cell, result);

        return result;
    };
    // R12, R54: a summary overlaps every place inside it, so a path whose value holds the summary again overlaps it all.
    const overlaps = (left: string, right: string): boolean =>
        isOverlapping(left, right) || listReentries(left).some((reentry) => isWithin(right, reentry.summary)) || listReentries(right).some((reentry) => isWithin(left, reentry.summary));
    const tools = { normalizePath, listReentries, getPathType, overlaps };
    pathTools.set(names, tools);

    return tools;
}

function getRoot(path: string): string {
    return path.split(".")[0] as string;
}

function hasDereference(place: Place): boolean {
    return place.kind === "dereference" || place.kind === "index" || (place.kind === "field" && hasDereference(place.of));
}

function formatPath(place: Place): string {
    switch (place.kind) {
        case "name":
            return place.name;
        case "field":
            return `${formatPath(place.of)}.${place.field}`;
        case "dereference":
        case "index":
            throw new Error("internal: a path cannot contain a dereference");
    }
}

// Ends the evaluation of a `tryExit` node at the call that fails.
class StopAtTry extends Error {}

class Rejection extends Error {
    readonly rule: Rule;
    readonly line: number;

    constructor(rule: Rule, line: number, message: string) {
        super(message);
        this.rule = rule;
        this.line = line;
    }
}

// A function body ends with its `return`, the check of its write reference parameters, and the free of its frame.
function buildGraph(body: Statement[], declaration: FunctionDeclaration | null, names: Map<string, NameInfo>): { nodes: Node[]; entry: number } {
    const nodes: Node[] = [];
    const addNode = (node: Node): number => {
        nodes.push(node);

        return nodes.length - 1;
    };
    const exit = addNode({ kind: "junction", line: 0, successors: [] });

    // R39, R46: deferred statements run in reverse order of registration. `errdefer` runs only on an error.
    const buildDeferred = (deferred: DeferStatement[], kind: ExitKind, next: number): number => {
        let current = next;
        for (const statement of deferred) {
            if (kind === "error" || !statement.onError) {
                current = addNode({ kind: "statement", statement: statement.statement, line: statement.statement.line, successors: [current] });
            }
        }

        return current;
    };
    // R45: an exit leaves every scope in `frames`, from the inner one to the outer one. Each runs its deferred statements,
    // then its names end (R10, R37). The outermost frame is the function body: R22 checks the parameters before its names end.
    // `isEarly`: the exit is a `return`, `fail` or `try` before the end of the body.
    const buildExit = (kind: ExitKind, frames: ScopeFrame[], line: number, isEarly: boolean): number => {
        let current = exit;
        frames.forEach((frame, depth) => {
            const exitDetails = isEarly ? { exit: kind, abandoned: frame.abandoned } : {};
            current = addNode({ kind: "free", names: frame.names, line, successors: [current], ...exitDetails });
            if (depth === 0 && declaration) {
                current = addNode({ kind: "parameterCheck", line, successors: [current] });
            }
            current = buildDeferred(frame.deferred, kind, current);
        });

        return current;
    };
    // A statement with `try` inside may also leave through an error, right after the call under each `try` (R45).
    const addTryExits = (node: number, expressions: Expression[], frames: ScopeFrame[], line: number): number => {
        const tries = expressions.flatMap(listTries);
        if (tries.length === 0) {
            return node;
        }
        const errorExit = buildExit("error", frames, line, true);
        const exits = tries.map((stopAt) => addNode({ kind: "tryExit", expressions, stopAt, line, successors: [errorExit] }));

        return addNode({ kind: "junction", line, successors: [node, ...exits] });
    };
    const buildSimple = (statement: SimpleStatement, next: number, frames: ScopeFrame[]): number => {
        const node = addNode({ kind: "statement", statement, line: statement.line, successors: [next] });

        return statement.kind === "free" || statement.kind === "close" ? node : addTryExits(node, [statement.value], frames, statement.line);
    };
    // `frames`: the scopes around this one. `extraNames`: names that the scope has before its first statement, such as a
    // loop binding. `buildEnd` builds the normal end of the scope from the complete frame.
    const buildScope = (statements: Statement[], frames: ScopeFrame[], extraNames: string[], buildEnd: (frame: ScopeFrame) => number): number => {
        const frame: ScopeFrame = { names: [...extraNames], deferred: [], abandoned: [] };
        const snapshots: ScopeFrame[] = [];
        for (const statement of statements) {
            snapshots.push({ names: [...frame.names], deferred: [...frame.deferred], abandoned: [] });
            if (statement.kind === "declare") {
                frame.names.push(statement.name);
            } else if (statement.kind === "defer") {
                frame.deferred.push(statement);
            }
        }
        let current = buildEnd(frame);
        for (let index = statements.length - 1; index >= 0; index -= 1) {
            const statement = statements[index] as Statement;
            if (statement.kind !== "defer") {
                current = buildStatement(statement, current, [...frames, snapshots[index] as ScopeFrame]);
            }
        }

        return current;
    };
    // R1: names declared directly in a block are freed at its end. R37 checks there that none of them still owns a value.
    // R39: deferred statements run at the end of the block, before its names end.
    const buildBlock = (statements: Statement[], endLine: number, next: number, frames: ScopeFrame[], extraNames: string[] = []): number =>
        buildScope(statements, frames, extraNames, (frame) => buildDeferred(frame.deferred, "return", addNode({ kind: "free", names: frame.names, line: endLine, successors: [next] })));
    const buildStatement = (statement: Statement, next: number, frames: ScopeFrame[]): number => {
        switch (statement.kind) {
            case "declare":
            case "assign":
            case "expression":
            case "append":
            case "free":
            case "close":
                return buildSimple(statement, next, frames);
            case "defer":
                throw new Error("internal: a defer statement must be moved to the end of its scope");
            case "for": {
                // R29: the slice stays in a hidden name for the whole loop. Each iteration borrows `hidden[_]`.
                // R41: a `drain` loop moves the list into the hidden name instead. Each iteration moves an element out.
                const hidden = `__for${statement.id}`;
                const exitFree = addNode({ kind: "free", names: [hidden], line: statement.endLine, successors: [next] });
                const head = addNode({ kind: "junction", line: statement.line, successors: [] });
                const loopFrame: ScopeFrame = { names: [hidden], deferred: [], abandoned: statement.drain ? [hidden] : [] };
                const bodyEntry = buildBlock(statement.body, statement.endLine, head, [...frames, loopFrame], [statement.binding]);
                const declareHidden = (successor: number): number =>
                    buildSimple({ kind: "declare", mutable: false, name: hidden, value: statement.iterable, line: statement.line }, successor, frames);
                if (statement.drain) {
                    const drainBind = addNode({ kind: "drainBind", hidden, binding: statement.binding, line: statement.line, successors: [bodyEntry] });
                    (nodes[head] as Node).successors = [drainBind, exitFree];

                    return declareHidden(head);
                }
                const element: Place = { kind: "index", of: { kind: "name", name: hidden }, index: { kind: "literal", value: 0 } };
                const hiddenType = (names.get(hidden) as NameInfo).type;
                const bindAccess = hiddenType.kind === "slice" ? hiddenType.access : "read";
                const bind = addNode({
                    kind: "statement",
                    statement: { kind: "declare", mutable: false, name: statement.binding, value: { kind: "borrow", access: bindAccess, place: element }, line: statement.line },
                    line: statement.line,
                    successors: [bodyEntry],
                });
                (nodes[head] as Node).successors = [bind, exitFree];

                return declareHidden(head);
            }
            case "block":
                return buildBlock(statement.body, statement.endLine, next, frames);
            case "if": {
                const thenEntry = buildBlock(statement.then, statement.thenEndLine, next, frames);
                const otherwiseEntry = statement.otherwise ? buildBlock(statement.otherwise, statement.otherwiseEndLine, next, frames) : next;

                return addNode({ kind: "junction", line: statement.line, successors: [thenEntry, otherwiseEntry] });
            }
            case "while": {
                const head = addNode({ kind: "junction", line: statement.line, successors: [] });
                const bodyEntry = buildBlock(statement.body, statement.endLine, head, frames);
                (nodes[head] as Node).successors = [bodyEntry, next];

                return head;
            }
            case "return": {
                // R45: a `return` evaluates its value before anything ends, and R21 checks it there.
                const exitEntry = buildExit("return", frames, statement.line, true);
                if (!statement.value) {
                    return exitEntry;
                }
                const node = addNode({ kind: "return", value: statement.value, line: statement.line, successors: [exitEntry] });

                return addTryExits(node, [statement.value], frames, statement.line);
            }
            case "fail":
                return buildExit("error", frames, statement.line, true);
            case "match": {
                // R50: each arm is a block whose binding borrows the payload `place.Case`, with `*` or with `&`.
                const arms = statement.arms.map((arm) => {
                    const bodyEntry = buildBlock(arm.body, arm.endLine, next, frames, [arm.binding]);
                    const payload: Place = { kind: "field", of: statement.place, field: arm.caseName };
                    const binding: SimpleStatement = { kind: "declare", mutable: false, name: arm.binding, value: { kind: "borrow", access: statement.access, place: payload }, line: arm.line };

                    return addNode({ kind: "statement", statement: binding, line: arm.line, successors: [bodyEntry] });
                });

                return addNode({ kind: "junction", line: statement.line, successors: arms });
            }
        }
    };

    if (!declaration) {
        // The program body is a scope too: its names end at the end of the program. An error leaves it like any scope.
        return { nodes, entry: buildScope(body, [], [], (frame) => buildExit("return", [frame], findLastLine(body), false)) };
    }
    // R39: in a function body, the deferred statements run after the return value is evaluated.
    const parameters = declaration.parameters.map((parameter) => parameter.name);
    const entry = buildScope(body, [], parameters, (frame) => {
        const tail = buildExit("return", [frame], declaration.endLine, false);
        if (!declaration.result) {
            return tail;
        }
        const node = addNode({ kind: "return", value: declaration.result, line: declaration.resultLine, successors: [tail] });

        return addTryExits(node, [declaration.result], [frame], declaration.resultLine);
    });

    return { nodes, entry };
}

// The `try` expressions in evaluation order. A closure body cannot fail (R47), so the search does not enter closures.
function listTries(expression: Expression): Expression[] {
    switch (expression.kind) {
        case "add":
            return [...listTries(expression.left), ...listTries(expression.right)];
        case "structure":
            return expression.fields.flatMap((field) => listTries(field.value));
        case "box":
        case "variant":
        case "replace":
        case "create":
            return listTries(expression.value);
        case "list":
            return expression.elements.flatMap(listTries);
        case "call":
            return expression.arguments.flatMap((argument) => listTries(argument.value));
        case "try":
            return [...listTries(expression.call), expression];
        default:
            return [];
    }
}

function findLastLine(statements: Statement[]): number {
    return Math.max(
        0,
        ...statements.map((statement) => {
            switch (statement.kind) {
                case "if":
                    return Math.max(statement.line, statement.thenEndLine, statement.otherwiseEndLine);
                case "block":
                case "while":
                case "for":
                case "match":
                    return statement.endLine;
                default:
                    return statement.line;
            }
        }),
    );
}

function cloneHolder(holder: Holder): Holder {
    return { targets: new Set(holder.targets), loans: holder.loans.map((loan) => ({ ...loan })), parents: new Set(holder.parents), permits: new Set(holder.permits) };
}

// The places that a reference may access: its targets, and the places it locks.
function listAccessibleCells(holder: Holder): Set<string> {
    return new Set([...holder.targets, ...holder.loans.filter((loan) => loan.kind !== "keep").map((loan) => loan.cell)]);
}

type Overlaps = (left: string, right: string) => boolean;

function isAnyOverlapping(left: Iterable<string>, right: Iterable<string>, overlaps: Overlaps): boolean {
    const others = [...right];

    return [...left].some((cell) => others.some((other) => overlaps(cell, other)));
}

// One possible origin of a reference: the places it may access, what it permits, and the holders at that point.
type Alternative = { cells: Set<string>; permits: Set<string>; holders: Map<string, Holder> };

// R58: the reference comes from one of the alternatives, and the checker does not know which one. So it permits a holder
// only if every alternative does. An alternative that shares no place with the holder cannot break the holder's loans.
function mergePermits(alternatives: Alternative[], overlaps: Overlaps): Set<string> {
    const candidates = new Set(alternatives.flatMap((alternative) => [...alternative.permits]));
    const isPermittedBy = (alternative: Alternative, name: string): boolean => {
        if (alternative.permits.has(name)) {
            return true;
        }
        const holder = alternative.holders.get(name);

        return !holder || !isAnyOverlapping(alternative.cells, listAccessibleCells(holder), overlaps);
    };

    return new Set([...candidates].filter((name) => alternatives.every((alternative) => isPermittedBy(alternative, name))));
}

function cloneState(state: State): State {
    return { holders: new Map([...state.holders].map(([name, holder]) => [name, cloneHolder(holder)])), consumed: new Set(state.consumed), owners: new Set(state.owners) };
}

function mergeHolders(left: Holder, right: Holder, overlaps: Overlaps, leftHolders: Map<string, Holder>, rightHolders: Map<string, Holder>): Holder {
    const loans = [...left.loans];
    for (const loan of right.loans) {
        if (!loans.some((existing) => existing.kind === loan.kind && existing.cell === loan.cell)) {
            loans.push({ ...loan });
        }
    }

    const permits = mergePermits(
        [
            { cells: listAccessibleCells(left), permits: left.permits, holders: leftHolders },
            { cells: listAccessibleCells(right), permits: right.permits, holders: rightHolders },
        ],
        overlaps,
    );

    return { targets: new Set([...left.targets, ...right.targets]), loans, parents: new Set([...left.parents, ...right.parents]), permits };
}

function mergeStates(left: State, right: State, overlaps: Overlaps): State {
    const holders = new Map<string, Holder>();
    for (const name of new Set([...left.holders.keys(), ...right.holders.keys()])) {
        const leftHolder = left.holders.get(name);
        const rightHolder = right.holders.get(name);
        holders.set(name, leftHolder && rightHolder ? mergeHolders(leftHolder, rightHolder, overlaps, left.holders, right.holders) : cloneHolder((leftHolder ?? rightHolder) as Holder));
    }

    return { holders, consumed: new Set([...left.consumed, ...right.consumed]), owners: new Set([...left.owners, ...right.owners]) };
}

function describeState(state: State): string {
    const holders = [...state.holders]
        .sort(([left], [right]) => left.localeCompare(right))
        .map(([name, holder]) => {
            const loans = holder.loans.map((loan) => `${loan.kind}:${loan.cell}`).sort();

            return `${name}>${[...holder.targets].sort().join(",")}|${loans.join(",")}|${[...holder.parents].sort().join(",")}|${[...holder.permits].sort().join(",")}`;
        });

    return `${holders.join(";")}#${[...state.consumed].sort().join(",")}#${[...state.owners].sort().join(",")}`;
}

// The path whose old value a node replaces for sure, if any.
function getDefinedPath(node: Node): string | null {
    if (node.kind === "drainBind") {
        return node.binding;
    }
    if (node.kind !== "statement") {
        return null;
    }
    const statement = node.statement;
    if (statement.kind === "declare") {
        return statement.name;
    }
    if (statement.kind === "expression" || statement.kind === "append" || statement.kind === "free" || statement.kind === "close") {
        return null;
    }

    return hasDereference(statement.target) ? null : formatPath(statement.target);
}

// Runs one node on a copy of its state. "propagate" computes the state after the node, "record" lists the values
// the node reads in evaluation order, and "check" applies the rules.
function executeNode(environment: Environment, node: Node, inState: State, mode: Mode, recordedUses: string[], context: CheckContext | null): State {
    const { names, structures, functions, arenaSites, explicitFrees } = environment;
    const { normalizePath, listReentries, overlaps } = getPathTools(environment);
    const state = cloneState(inState);
    const isOwnerType = (type: Type): boolean => mustConsume(type, structures, explicitFrees);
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
                if (!result.has(key) && [...result].some((path) => isInsideValue(key, path))) {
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

    // R54: a value at a path inside an inline summary holds every value of that summary too.
    const isInsideValue = (key: string, path: string): boolean => isWithinInline(key, path) || listReentries(path).some((reentry) => isWithinInline(key, reentry.summary));
    const listHoldersWithin = (path: string): string[] => [...state.holders.keys()].filter((key) => isInsideValue(key, path));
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

    // R58: the holders that an access through `via` is exempt from: `via` itself, and every holder that `via` permits.
    // A reference that is made through `via` permits the same holders: the access that makes it was checked against all others.
    const collectExempt = (via: Set<string>): Set<string> => {
        const alternatives = [...via].map((name): Alternative => {
            const holder = state.holders.get(name);

            return { cells: holder ? listAccessibleCells(holder) : new Set(), permits: holder?.permits ?? new Set(), holders: state.holders };
        });

        return new Set([...via, ...mergePermits(alternatives, overlaps), ...[...via].flatMap(listArenaSources)]);
    };

    const collectParents = (holderNames: string[]): Set<string> => new Set(holderNames.flatMap((name) => [name, ...(state.holders.get(name)?.parents ?? [])]));

    // R8, R9, R12: an access conflicts with a loan on the same cell held by another holder that is in use.
    // The accessing holders and every holder they were reached through are exempt (see `collectExempt`).
    const accessCell = (cell: string, accessMode: "read" | "write", via: Set<string>): void => {
        if (!isChecking) {
            return;
        }
        const exempt = collectExempt(via);
        for (const temporary of temporaries) {
            for (const loan of temporary.loans) {
                if (loan.kind === "keep" || !overlaps(loan.cell, cell)) {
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
                if (loan.kind === "keep" || !overlaps(loan.cell, cell)) {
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

    // R57: a value that leaves its place as a whole takes the loans of the holders inside it to a new owner: a copy, a move,
    // a borrow of the place itself, a captured place, or the old value of `replace`. The new owner, such as a callee, can
    // use them without a path through these holders. A reference reached through one of these holders has only a `keep`
    // loan on it, so each loan that leaves is checked again, like an access, with the access it gives. `limit` is the
    // access of the operation: a borrow with `*` gives at most read access to everything behind the place.
    // The check follows each chain of references, because `&keeper` also gives access to everything behind `keeper`.
    const checkLeavingLoans = (cells: Set<string>, limit: "read" | "write"): void => {
        if (!isChecking) {
            return;
        }
        const visited = new Set<string>();
        const visit = (key: string, mode: "read" | "write"): void => {
            const visitKey = `${key}|${mode}`;
            const holder = state.holders.get(key);
            if (!holder || visited.has(visitKey)) {
                return;
            }
            visited.add(visitKey);
            for (const loan of holder.loans) {
                if (loan.kind === "keep") {
                    continue;
                }
                const loanMode = mode === "write" && loan.kind === "unique" ? "write" : "read";
                // R43: read access to a whole arena reaches only its allocation state. Its cells need references of their own.
                const isArenaRead = loanMode === "read" && getPathType(loan.cell).kind === "arena";
                accessCell(isArenaRead ? `${loan.cell}.#alloc` : loan.cell, loanMode, new Set([key]));
                for (const inner of isArenaRead ? [] : listHoldersWithin(loan.cell)) {
                    visit(inner, loanMode);
                }
            }
        };
        for (const cell of cells) {
            for (const key of listHoldersWithin(cell)) {
                visit(key, limit);
            }
            // A cell in an arena also holds what callees stored into the arena (see `collectArenaTargets`).
            for (const key of listArenaSources(cell)) {
                visit(key, limit);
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
        if (place.kind === "index") {
            return (inner as Extract<Type, { kind: "slice" }>).element;
        }
        if (inner.kind !== "reference" && inner.kind !== "box") {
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
        if (innerType.kind === "box") {
            return isWritablePath(place.of);
        }
        if (innerType.kind === "slice") {
            return innerType.access === "write" && isWritablePath(place.of);
        }

        return innerType.kind === "reference" && innerType.access === "write" && isWritablePath(place.of);
    };

    // The value in a box can be written exactly when the box can.
    const isWritablePlace = (place: Place): boolean => {
        if (place.kind === "name") {
            return (names.get(place.name) as NameInfo).mutable;
        }
        if (place.kind === "field" || (place.kind === "dereference" && getPlaceType(place.of).kind === "box")) {
            return isWritablePlace(place.of);
        }

        return isWritablePath(place);
    };

    // R13: every reference on the path is accessed with the mode of the final operation.
    // Following a reference reads the value of the name that holds it, so it is a use of that name.
    const resolvePlace = (place: Place, accessMode: "read" | "write"): ResolvedPlace => {
        if (place.kind === "name") {
            return { cells: new Set([place.name]), via: new Set(), holders: [] };
        }
        if (place.kind === "field") {
            const inner = resolvePlace(place.of, accessMode);

            return { ...inner, cells: new Set([...inner.cells].map((cell) => stepCell(cell, place.field))) };
        }
        const inner = resolvePlace(place.of, accessMode);
        if (place.kind === "index") {
            // R28: the checker cannot tell indexes apart, so every element is the place `list._`.
            const elements = new Set<string>();
            for (const cell of inner.cells) {
                markUse(cell);
                accessCell(cell, accessMode, inner.via);
                for (const target of followHolder(cell, getPlaceType(place))) {
                    elements.add(target);
                }
            }
            evaluateExpression(place.index);

            return { cells: elements, via: inner.cells, holders: [...inner.holders, ...inner.cells] };
        }
        if (getPlaceType(place.of).kind === "box") {
            // The value in a box is part of the box: following it reads the box like a field, without a holder.
            for (const cell of inner.cells) {
                markUse(cell);
                accessCell(cell, accessMode, inner.via);
            }

            return { ...inner, cells: new Set([...inner.cells].map((cell) => stepCell(cell, "box"))) };
        }
        const targets = new Set<string>();
        for (const cell of inner.cells) {
            markUse(cell);
            accessCell(cell, accessMode, inner.via);
            for (const target of followHolder(cell, getPlaceType(place))) {
                targets.add(target);
            }
        }

        return { cells: targets, via: inner.cells, holders: [...inner.holders, ...inner.cells] };
    };

    // An arrow says "points into this place", so a target can be a container of the real target.
    // Following the reference narrows each target to the places inside it that have the referenced type.
    // `expected` is the referenced type, if the caller knows it. A cell in an arena may have no type of its own.
    const followHolder = (cell: string, expected?: Type): Set<string> => {
        const holder = state.holders.get(cell);
        const arena = getPathType(cell).kind === "arena" ? cell : findEnclosingArena(cell);
        if (!holder && arena === null) {
            // A name holds no reference when no path gives it one. That happens in a `match` arm of a case that no path
            // makes active, which never runs with this value. It also happens in the first passes after a statement
            // that the check pass rejects, such as replacing an arena whose values are still in use.
            return new Set();
        }
        const targets = new Set(holder?.targets ?? []);
        if (arena !== null) {
            for (const target of collectArenaTargets(cell, arena)) {
                targets.add(target);
            }
        }
        const referenceType = getPathType(cell);
        const referenced = expected ?? (referenceType.kind === "reference" ? referenceType.target : referenceType.kind === "slice" ? referenceType.element : null);

        return referenced ? narrowToType(targets, referenced) : targets;
    };

    // The holders whose targets `collectArenaTargets` adds for a cell in an arena. A read through the cell is a read through them.
    const listArenaSources = (cell: string): string[] => {
        const arena = getPathType(cell).kind === "arena" ? cell : findEnclosingArena(cell);
        if (arena === null) {
            return [];
        }

        return [`${arena}.#refs`, ...(classifyArenaCell(cell, arena) === "unknown" ? listHoldersWithin(arena) : [])];
    };

    // The longest path that `path` lies strictly inside and that is an arena, if any.
    const findEnclosingArena = (path: string): string | null => {
        const [root, ...segments] = path.split(".");
        let type = (names.get(root as string) as NameInfo).type;
        let current = root as string;
        let arena: string | null = null;
        for (const segment of segments) {
            if (type.kind === "arena") {
                arena = current;
            }
            type = stepType(type, segment, structures, arenaSites);
            current = `${current}.${segment}`;
        }

        return arena;
    };

    // How much the checker knows about a cell of an arena:
    // - "created": a place that `create` made in this body, `arena.#<id>`. Only this body stored references into it.
    // - "fresh": a place that a call with a `new` arrow made, `arena.#c<id>`. The callee may link it to other cells.
    // - "unknown": the arena itself, standing for any of its cells, or a path inside such a cell.
    const classifyArenaCell = (cell: string, arena: string): "created" | "fresh" | "unknown" => {
        const segment = cell === arena ? "" : (cell.slice(arena.length + 1).split(".")[0] as string);
        if (segment.startsWith("#c")) {
            return "fresh";
        }

        return segment.startsWith("#") ? "created" : "unknown";
    };

    // A field of a whole arena is the arena again: the checker cannot tell which cell holds the field.
    // R54: a step into a recursive type can end in a summary.
    const stepCell = (cell: string, segment: string): string => (getPathType(cell).kind === "arena" && !segment.startsWith("#") ? cell : normalizePath(`${cell}.${segment}`));

    // Where a reference stored in a cell of an arena may point, beyond the holder at the cell itself:
    // 1. Wherever a callee stored references into the arena: the holder `arena.#refs` (R22).
    // 2. For a fresh or unknown cell: into the arena itself, because a callee may link the cells of an arena.
    // 3. For an unknown cell, which may be any cell: anywhere a reference in the arena points.
    const collectArenaTargets = (cell: string, arena: string): Set<string> => {
        const targets = new Set<string>();
        const stored = state.holders.get(`${arena}.#refs`);
        if (stored) {
            markUse(`${arena}.#refs`);
            stored.targets.forEach((target) => targets.add(target));
        }
        const knowledge = classifyArenaCell(cell, arena);
        if (knowledge === "created") {
            return targets;
        }
        targets.add(arena);
        if (knowledge === "fresh") {
            return targets;
        }
        markUse(arena);
        for (const key of listHoldersWithin(arena)) {
            (state.holders.get(key) as Holder).targets.forEach((target) => targets.add(target));
        }

        return targets;
    };

    const mergeInState = (left: Holder, right: Holder): Holder => mergeHolders(left, right, overlaps, state.holders, state.holders);

    // R58: the holders at `keys` get new references. A permission names a holder with its old reference, so it ends here,
    // unless the new reference shares no place with the holder that has the permission.
    const endPermits = (stored: Value): void => {
        for (const [key, added] of stored) {
            const cells = listAccessibleCells(added);
            for (const holder of state.holders.values()) {
                if (holder.permits.has(key) && isAnyOverlapping(listAccessibleCells(holder), cells, overlaps)) {
                    holder.permits.delete(key);
                }
            }
        }
    };

    // R59: a place that stands for many values cannot hold two write references where one was reached through the other.
    // The checker sees one holder, so it could not tell an access through the first from an access through the second.
    const checkSummaryStore = (key: string, added: Holder): void => {
        for (const other of [key, ...listArenaSources(key)]) {
            const existing = state.holders.get(other);
            if (!isChecking || !existing || !added.parents.has(other)) {
                continue;
            }
            const addsWriter = added.loans.some((loan) => loan.kind === "unique" && isAnyOverlapping([loan.cell], listAccessibleCells(existing), overlaps));
            const hasWriter = existing.loans.some((loan) => loan.kind === "unique" && isAnyOverlapping([loan.cell], listAccessibleCells(added), overlaps));
            if (addsWriter || hasWriter) {
                reject("R9", `the new reference in '${key}' was reached through a write reference in '${other}', and the checker cannot tell the two apart`);
            }
        }
    };

    // Adds the references of a value to places that keep their old references too.
    const addToHolders = (stored: Value): void => {
        for (const [key, holder] of stored) {
            const existing = state.holders.get(key);
            const added = cloneHolder(holder);
            added.permits.delete(key);
            state.holders.set(key, existing ? mergeInState(existing, added) : added);
        }
    };

    const mergeIntoValue = (value: Value, path: string, holder: Holder): void => {
        const existing = value.get(path);
        value.set(path, existing ? mergeInState(existing, holder) : cloneHolder(holder));
    };

    const readValue = (cells: Set<string>): Value => {
        const value: Value = new Map();
        for (const cell of cells) {
            for (const key of [...state.holders.keys()].filter((candidate) => isWithinInline(candidate, cell))) {
                mergeIntoValue(value, key === cell ? "" : key.slice(cell.length + 1), state.holders.get(key) as Holder);
            }
            // R54: the value holds every value of a summary it reaches again. Its references sit behind the route there.
            for (const { summary, route } of listReentries(cell)) {
                for (const key of [...state.holders.keys()].filter((candidate) => isWithinInline(candidate, summary))) {
                    mergeIntoValue(value, key === summary ? route : `${route}.${key.slice(summary.length + 1)}`, state.holders.get(key) as Holder);
                }
            }
        }

        return value;
    };

    // Reads a value of a known type. A cell in an arena may hold references that no holder there records (see
    // `collectArenaTargets`), so each reference in the value also gets those targets. A whole arena that stands for one
    // of its cells has no holders at the value's paths at all.
    // A closure also stands for any value it holds, when a reference from a call of the closure points into it (R56). Its
    // holders sit at the paths of its captures, not at the paths of the value. So each reference in the value may be any
    // reference that the closure holds, and a value without references holds none. Reading the closure's holders at their
    // own paths gave keys that are not places of the value, and a loop could make such keys longer without end.
    const readTypedValue = (cells: Set<string>, type: Type): Value => {
        const isStandIn = (cell: string): boolean => getPathType(cell).kind === "arena" && type.kind !== "arena";
        const isClosureStandIn = (cell: string): boolean => {
            const cellType = getPathType(cell);

            return (cellType.kind === "function" && !isSameType(cellType, type)) || (cellType.kind === "unit" && isInsideClosure(cell));
        };
        const value = readValue(new Set([...cells].filter((cell) => !isStandIn(cell) && !isClosureStandIn(cell))));
        for (const cell of [...cells].filter(isClosureStandIn)) {
            for (const relative of listReferencePaths(type, structures)) {
                for (const key of listHoldersWithin(cell)) {
                    mergeIntoValue(value, relative, state.holders.get(key) as Holder);
                }
            }
        }
        for (const cell of cells) {
            const arena = isStandIn(cell) ? cell : findEnclosingArena(cell);
            if (arena === null) {
                continue;
            }
            const targets = collectArenaTargets(cell, arena);
            for (const relative of listReferencePaths(type, structures)) {
                const kind = getAccessAt(type, relative);
                mergeIntoValue(value, relative, { targets: new Set(targets), loans: [...targets].map((target) => ({ kind, cell: target })), parents: new Set(), permits: new Set() });
            }
        }

        return value;
    };

    // R11: with one possible target, a store replaces the old references there. With several, any of them may hold the new value.
    // The same holds for one place that stands for several values: the elements of a list (R28), or a place in an arena (R43).
    // A whole arena also stands for any one of its cells, when a value that is not an arena is stored into it.
    // R54: a summary place stands for many values too, so a store into it or into a place inside it is weak.
    const storeValue = (cells: Set<string>, value: Value, storedType?: Type): void => {
        const isSummary = (cell: string): boolean =>
            cell.split(".").some((segment) => segment === "_" || isSummarySegment(segment)) || findEnclosingArena(cell) !== null || (getPathType(cell).kind === "arena" && storedType !== undefined && storedType.kind !== "arena");
        const isStrong = cells.size === 1 && ![...cells].some(isSummary);
        const storedByCell = [...cells].map((cell) => {
            // Several paths of the value can end in the same summary. Their references merge there.
            const stored: Value = new Map();
            for (const [relative, holder] of value) {
                mergeIntoValue(stored, normalizePath(relative === "" ? cell : `${cell}.${relative}`), holder);
            }

            return { cell, stored };
        });
        for (const { cell, stored } of storedByCell) {
            for (const [key, holder] of stored) {
                if (isSummary(cell) || isSummary(key)) {
                    checkSummaryStore(key, holder);
                }
            }
            endPermits(stored);
        }
        for (const { cell, stored } of storedByCell) {
            if (!isStrong) {
                addToHolders(stored);
                continue;
            }
            const replaced = new Set([...listHoldersWithin(cell), ...stored.keys()]);
            replaced.forEach((key) => state.holders.delete(key));
            for (const [key, holder] of stored) {
                const added = cloneHolder(holder);
                replaced.forEach((name) => added.permits.delete(name));
                state.holders.set(key, added);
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
                checkLeavingLoans(resolved.cells, "write");
                const value = readTypedValue(resolved.cells, getPlaceType(expression.place));
                if (isMove) {
                    if (expression.place.kind !== "name") {
                        reject("R3", "a moving value cannot be moved out of a field or a place behind a reference");
                    } else if (environment.captures?.has(expression.place.name)) {
                        // A capture lives outside the closure body. Moving it out would leave the closure, or its owner, empty.
                        reject("R3", `the closure cannot move the captured value '${expression.place.name}' out`);
                    } else {
                        consumeName(expression.place.name);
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
                checkLeavingLoans(resolved.cells, accessMode);
                // R57: a loan of its own kind on the target, and only `keep` loans on the holders on its way, like a call
                // result (R52). This also covers the bindings of `match` and `for`, which `buildGraph` makes borrows.
                const kind: LoanKind = accessMode === "write" ? "unique" : "shared";
                const loans: Loan[] = [...[...resolved.cells].map((cell) => ({ kind, cell })), ...resolved.holders.map((cell) => ({ kind: "keep" as const, cell }))];

                return new Map([["", { targets: new Set(resolved.cells), loans, parents: collectParents(resolved.holders), permits: collectExempt(resolved.via) }]]);
            }
            case "call":
                return evaluateCall(expression);
            case "closure":
                return evaluateClosure(expression);
            case "box": {
                const value: Value = new Map();
                for (const [relative, holder] of evaluateExpression(expression.value)) {
                    value.set(relative === "" ? "box" : `box.${relative}`, holder);
                }

                return value;
            }
            case "list": {
                const value: Value = new Map();
                for (const element of expression.elements) {
                    for (const [relative, holder] of evaluateExpression(element)) {
                        mergeIntoValue(value, relative === "" ? "_" : `_.${relative}`, holder);
                        holdTemporary(holder);
                    }
                }

                return value;
            }
            case "open":
            case "arena":
                return new Map();
            case "size": {
                requireNotConsumed(expression.place);
                const resolved = resolvePlace(expression.place, "read");
                for (const cell of resolved.cells) {
                    markUse(cell);
                    accessCell(cell, "read", resolved.via);
                }

                return new Map();
            }
            case "replace":
                return evaluateReplace(expression);
            case "create":
                return evaluateCreate(expression);
            case "variant": {
                // R49: the payload of a case sits at the place `union.Case`.
                const value: Value = new Map();
                for (const [relative, holder] of evaluateExpression(expression.value)) {
                    value.set(relative === "" ? expression.caseName : `${expression.caseName}.${relative}`, holder);
                }

                return value;
            }
            case "try": {
                // R48: the arguments are moved into the call, also when it fails.
                const value = evaluateCall(expression.call);
                if (node.kind === "tryExit" && node.stopAt === expression) {
                    throw new StopAtTry();
                }

                return value;
            }
            case "items": {
                // A slice borrows the elements of a list: a loan on `list._`.
                requireNotConsumed(expression.place);
                const accessMode = expression.access;
                if (accessMode === "write" && !isWritablePlace(expression.place)) {
                    reject("R2", "mutableItems() needs a var list, or a list behind write references only");
                }
                const resolved = resolvePlace(expression.place, accessMode);
                const elements = new Set([...resolved.cells].map((cell) => normalizePath(`${cell}._`)));
                for (const cell of resolved.cells) {
                    markUse(cell);
                }
                for (const cell of elements) {
                    accessCell(cell, accessMode, resolved.via);
                }
                checkLeavingLoans(elements, accessMode);
                // R57: like a borrow, only `keep` loans on the holders on its way.
                const kind: LoanKind = accessMode === "write" ? "unique" : "shared";
                const loans: Loan[] = [...[...elements].map((cell) => ({ kind, cell })), ...resolved.holders.map((cell) => ({ kind: "keep" as const, cell }))];

                return new Map([["", { targets: elements, loans, parents: collectParents(resolved.holders), permits: collectExempt(resolved.via) }]]);
            }
        }
    };

    // R4, R37: a moved name owns nothing until it is assigned again.
    const consumeName = (name: string): void => {
        state.consumed.add(name);
        state.owners.delete(name);
    };

    // R42: `replace` is a write to the place, like an assignment, but it gives back the old value instead of dropping it.
    const evaluateReplace = (expression: Extract<Expression, { kind: "replace" }>): Value => {
        const value = evaluateExpression(expression.value);
        for (const holder of value.values()) {
            holdTemporary(holder);
        }
        requireNotConsumed(expression.place);
        if (!isWritablePlace(expression.place)) {
            reject("R2", "replace() needs a var, or a place behind write references only");
        }
        const resolved = resolvePlace(expression.place, "write");
        for (const cell of resolved.cells) {
            markUse(cell);
            accessCell(cell, "write", resolved.via);
        }
        checkLeavingLoans(resolved.cells, "write");
        const old = readTypedValue(resolved.cells, getPlaceType(expression.place));
        storeValue(resolved.cells, value, getPlaceType(expression.place));

        return old;
    };

    // R43: `create` reads only the arena's allocation state `arena.#alloc`, and moves the value into the new place
    // `arena.#<id>`. The result is a reference to that place, which overlaps no other place in the arena.
    const evaluateCreate = (expression: Extract<Expression, { kind: "create" }>): Value => {
        const value = evaluateExpression(expression.value);
        for (const holder of value.values()) {
            holdTemporary(holder);
        }
        requireNotConsumed(expression.arena);
        const resolved = resolvePlace(expression.arena, "read");
        const places = new Set<string>();
        for (const cell of resolved.cells) {
            markUse(`${cell}.#alloc`);
            accessCell(`${cell}.#alloc`, "read", resolved.via);
            places.add(`${cell}.#${expression.id}`);
        }
        storeValue(places, value);
        const kind: LoanKind = expression.access === "write" ? "unique" : "shared";
        // The path to the arena is only read, so the result keeps the references on it in use without writing them.
        const loans: Loan[] = [...[...places].map((cell) => ({ kind, cell })), ...resolved.holders.map((cell) => ({ kind: "shared" as const, cell }))];

        return new Map([["", { targets: places, loans, parents: collectParents(resolved.holders), permits: collectExempt(resolved.via) }]]);
    };

    const getPathType = (path: string): Type => {
        const [root, ...segments] = path.split(".");
        let type = (names.get(root as string) as NameInfo).type;
        for (const segment of segments) {
            type = stepType(type, segment, structures, arenaSites);
        }

        return type;
    };

    // A path that passes a closure, such as `action.*` or `peek.count`. The checker knows no types inside a closure.
    const isInsideClosure = (path: string): boolean => {
        const segments = path.split(".");

        return segments.slice(1).some((_, index) => getPathType(segments.slice(0, index + 1).join(".")).kind === "function");
    };

    // Keeps the places inside each target that have the expected type. See `followHolder`.
    // "Inside" means what `isWithinInline` allows in the callee: fields, cases, the value in a box and the elements of a
    // list (R24, R28). An arena stays whole: the checker cannot tell which of its cells a reference into it reaches.
    // R54: a step into a recursive type can end in a summary that the search has seen already, so it stops there.
    const narrowToType = (targets: Iterable<string>, expected: Type): Set<string> => {
        const narrowed = new Set<string>();
        const visited = new Set<string>();
        const visit = (path: string, type: Type): void => {
            if (visited.has(path)) {
                return;
            }
            visited.add(path);
            // A cell in an arena that the checker cannot name has no known type, so it stays too. R56: so does a closure, and
            // the unknown place behind it, such as `action.*` in a body: a reference from a call of the closure points there.
            if (isSameType(type, expected) || type.kind === "arena" || type.kind === "function" || (type.kind === "unit" && (findEnclosingArena(path) !== null || isInsideClosure(path)))) {
                narrowed.add(path);
            } else if (type.kind === "box" || type.kind === "list") {
                const inside = normalizePath(`${path}.${type.kind === "box" ? "box" : "_"}`);
                visit(inside, getPathType(inside));
            } else if (type.kind === "structure") {
                for (const field of (structures.get(type.name) as { fields: { name: string; type: Type }[] }).fields) {
                    visit(`${path}.${field.name}`, field.type);
                }
            }
        };
        for (const target of targets) {
            visit(target, getPathType(target));
        }

        return narrowed;
    };

    // The targets of every reference inside the cells: the meaning of `.*` on a structure at the end of an arrow.
    const collectTargetsInside = (cells: Set<string>): Set<string> => {
        const targets = new Set<string>();
        for (const cell of cells) {
            markUse(cell);
            for (const key of listHoldersWithin(cell)) {
                for (const target of followHolder(key)) {
                    targets.add(target);
                }
            }
        }

        return targets;
    };

    // R55: the cells and every place that the references inside them reach, transitively.
    const collectReachable = (cells: Set<string>): Set<string> => {
        const reached = new Set(cells);
        let pending = [...cells];
        while (pending.length > 0) {
            const next: string[] = [];
            for (const target of collectTargetsInside(new Set(pending))) {
                if (!reached.has(target)) {
                    reached.add(target);
                    next.push(target);
                }
            }
            pending = next;
        }

        return reached;
    };

    // Resolves an arrow of the callee's signature in the caller: the parameter stands for the argument value.
    // `parameterTypes` are the types at this call. `declaredTypes` are the types in the signature, which can contain type
    // parameters. The signature decides what `.*` means: on a declared type parameter, it means "wherever the references
    // inside point", whatever type the parameter has at this call (R36).
    // R56: `.*` on a closure means wherever its captures point, transitively (R55). The captures of the argument closure
    // already point at exact places, so they need no narrowing. `kinds` gets the loan kind of each capture, so that a
    // closure that comes back from the call writes the places it writes and reads the places it reads.
    const resolveArrowInCaller = (path: string, argumentValues: Map<string, Value>, parameterTypes: Map<string, Type>, declaredTypes: Map<string, Type> = parameterTypes, kinds?: Map<string, LoanKind>): Set<string> => {
        const [root, ...segments] = path.split(".");
        const argumentValue = argumentValues.get(root as string) as Value;
        let type = parameterTypes.get(root as string) as Type;
        let declared: Type | null = declaredTypes.get(root as string) as Type;
        let relative = "";
        let cells = null as Set<string> | null;
        for (const rawSegment of segments) {
            const isDeclaredParameter: boolean = declared?.kind === "parameter";
            // `.*` on a box enters the value the box owns, which stays inside the argument.
            const segment: string = rawSegment === "*" && type.kind === "box" && !isDeclaredParameter ? "box" : rawSegment;
            declared = declared && declared.kind !== "parameter" ? stepType(declared, segment, structures, arenaSites) : null;
            if (segment !== "*") {
                type = stepType(type, segment, structures, arenaSites);
                if (cells === null) {
                    relative = relative === "" ? segment : `${relative}.${segment}`;
                } else {
                    cells = new Set([...cells].map((cell: string) => stepCell(cell, segment)));
                }
                continue;
            }
            if (type.kind === "slice" && !isDeclaredParameter) {
                type = { kind: "reference", access: type.access, target: type.element };
            }
            if (type.kind !== "reference" || isDeclaredParameter) {
                // `.*` on a structure, a closure, or a declared type parameter, at the end: the targets of the references inside it.
                const isTransitive = !isDeclaredParameter;
                if (cells === null) {
                    cells = new Set<string>();
                    for (const [key, inside] of argumentValue) {
                        if (relative === "" || isWithinInline(key, relative)) {
                            const insideType = getHolderTypeAt(parameterTypes.get(root as string) as Type, key);
                            if (insideType === null) {
                                for (const target of inside.targets) {
                                    cells.add(target);
                                }
                                for (const loan of inside.loans.filter((candidate) => inside.targets.has(candidate.cell))) {
                                    kinds?.set(loan.cell, kinds.get(loan.cell) === "unique" ? "unique" : loan.kind);
                                }
                                continue;
                            }
                            for (const target of insideType.kind === "reference" ? narrowToType(inside.targets, insideType.target) : []) {
                                cells.add(target);
                            }
                        }
                    }
                } else {
                    cells = collectTargetsInside(cells);
                }
                // R55: on a structure, `.*` at the end is transitive: everything those targets reach, too. R56: the same on a closure.
                if (isTransitive) {
                    cells = collectReachable(cells);
                }
                continue;
            }
            const expected = type.target;
            if (cells === null) {
                cells = narrowToType(argumentValue.get(relative)?.targets ?? [], expected);
            } else {
                const followed = new Set<string>();
                for (const cell of cells) {
                    markUse(cell);
                    for (const target of state.holders.has(cell) || findEnclosingArena(cell) !== null ? followHolder(cell) : []) {
                        followed.add(target);
                    }
                }
                cells = followed;
            }
            type = expected;
        }

        return cells ?? new Set();
    };

    const getTypeAtRelative = (type: Type, relative: string): Type => {
        let current = type;
        for (const segment of relative === "" ? [] : relative.split(".")) {
            current = stepType(current, segment, structures, arenaSites);
        }

        return current;
    };

    // The type of the holder at `relative` inside a value of `type`, or null when the path enters a closure or a value of a
    // type parameter. The checker knows no types inside those, and their holders point at exact places already (R56).
    const getHolderTypeAt = (type: Type, relative: string): Type | null => {
        let current = type;
        for (const segment of relative === "" ? [] : relative.split(".")) {
            if (current.kind === "function" || current.kind === "parameter") {
                return null;
            }
            current = stepType(current, segment, structures, arenaSites);
        }

        return current.kind === "function" || current.kind === "parameter" ? null : current;
    };

    // R52: the holders an argument was reached through, as `keep` loans. Its own loans end with the call. A reference that
    // survives the call points where an arrow says, and only keeps these holders in use (R7).
    const listPathKeeps = (value: Value): Loan[] =>
        [...value.values()].flatMap((holder) => holder.loans.filter((loan) => !holder.targets.has(loan.cell)).map((loan) => ({ kind: "keep" as const, cell: loan.cell })));

    // The holders inside the given places and everything they reach.
    const listReachableHolders = (cells: Iterable<string>): Set<string> => {
        const found = new Set<string>();
        const visited = new Set<string>();
        const pending = [...cells];
        while (pending.length > 0) {
            const cell = pending.pop() as string;
            if (visited.has(cell)) {
                continue;
            }
            visited.add(cell);
            for (const key of [...listHoldersWithin(cell), ...listArenaSources(cell)]) {
                const holder = state.holders.get(key);
                if (holder) {
                    found.add(key);
                    pending.push(...holder.targets);
                }
            }
        }

        return found;
    };

    // The callee can follow any reference that an argument reaches, and its signature does not say which one it followed.
    const listParents = (value: Value): string[] => {
        const reachable = listReachableHolders([...value.values()].flatMap((holder) => [...holder.targets]));

        return [...value.values()].flatMap((holder) => [...holder.parents]).concat([...reachable]);
    };

    const getAccessAt = (type: Type, relative: string): LoanKind => {
        let current = type;
        for (const segment of relative === "" ? [] : relative.split(".")) {
            current = stepType(current, segment, structures, arenaSites);
        }

        return (current.kind === "reference" || current.kind === "slice") && current.access === "write" ? "unique" : "shared";
    };

    // R23: the callee may read every value that its arguments reach, so a call uses all of them.
    const markReachableUses = (value: Value): void => {
        const visited = new Set<string>();
        const pending = [...value.values()].flatMap((holder) => [...holder.targets]);
        while (pending.length > 0) {
            const cell = pending.pop() as string;
            if (visited.has(cell)) {
                continue;
            }
            visited.add(cell);
            markUse(cell);
            for (const key of listHoldersWithin(cell)) {
                pending.push(...followHolder(key));
            }
        }
    };

    // A call is checked with the callee's signature only.
    // R33: calling a closure that writes its captures is a write to the closure. The call reads everything its captures
    // reach, and its result points into the closure.
    const evaluateClosureCall = (expression: Extract<Expression, { kind: "call" }>): Value => {
        for (const argument of expression.arguments) {
            const value = evaluateExpression(argument.value);
            for (const holder of value.values()) {
                holdTemporary(holder);
            }
            markReachableUses(value);
        }
        const nameType = (names.get(expression.callee) as NameInfo).type;
        const closureType = (nameType.kind === "reference" ? nameType.target : nameType) as Extract<Type, { kind: "function" }>;
        const place: Place = nameType.kind === "reference" ? { kind: "dereference", of: { kind: "name", name: expression.callee } } : { kind: "name", name: expression.callee };
        requireNotConsumed(place);
        const accessMode = closureType.writes ? "write" : "read";
        if (accessMode === "write" && !isWritablePlace(place)) {
            reject("R2", `calling '${expression.callee}' writes its captures, so it needs a var or a write reference`);
        }
        const resolved = resolvePlace(place, accessMode);
        for (const cell of resolved.cells) {
            markUse(cell);
            accessCell(cell, accessMode, resolved.via);
        }
        markReachableUses(readValue(resolved.cells));
        const targets = new Set<string>(resolved.cells);
        const pending = [...resolved.cells];
        while (pending.length > 0) {
            const cell = pending.pop() as string;
            for (const key of listHoldersWithin(cell)) {
                for (const target of (state.holders.get(key) as Holder).targets) {
                    if (!targets.has(target)) {
                        targets.add(target);
                        pending.push(target);
                    }
                }
            }
        }
        const result: Value = new Map();
        for (const relative of listReferencePaths(closureType.result, structures)) {
            const kind = getAccessAt(closureType.result, relative);
            result.set(relative, { targets: new Set(targets), loans: [...targets].map((cell) => ({ kind, cell })), parents: new Set([...collectParents(resolved.holders), ...listReachableHolders(resolved.cells)]), permits: collectExempt(resolved.via) });
        }

        return result;
    };

    // R53: creating a closure borrows every captured place once, like `*path` or `&path`, or moves a `[^name]` in.
    // The path is resolved here, once: the closure points at the cells it reaches now. Like a call result (R52), it holds
    // only `keep` loans on the holders it was reached through, because it never follows them again.
    // The closure holds these loans at `closure.<path>`, with `/` for `.`, so that the key stays inside the closure's value.
    const evaluateClosure = (expression: Extract<Expression, { kind: "closure" }>): Value => {
        const captures = findClosureCaptures(environment, expression);
        const value: Value = new Map();
        for (const [path, mode] of captures) {
            if (mode === "move") {
                for (const [relative, holder] of evaluateExpression({ kind: "place", place: { kind: "name", name: path } })) {
                    value.set(relative === "" ? path : `${path}.${relative}`, holder);
                    holdTemporary(holder);
                }
                continue;
            }
            const place = parseCapturedPath(path);
            requireNotConsumed(place);
            if (mode === "write" && !isWritablePlace(place)) {
                reject("R2", `the closure writes '${path}', which is a val, a field of a val, or behind a read reference`);
            }
            const resolved = resolvePlace(place, mode);
            for (const cell of resolved.cells) {
                accessCell(cell, mode, resolved.via);
            }
            checkLeavingLoans(resolved.cells, mode);
            const kind: LoanKind = mode === "write" ? "unique" : "shared";
            const loans: Loan[] = [...[...resolved.cells].map((cell) => ({ kind, cell })), ...resolved.holders.map((cell) => ({ kind: "keep" as const, cell }))];
            const holder: Holder = { targets: new Set(resolved.cells), loans, parents: collectParents(resolved.holders), permits: collectExempt(resolved.via) };
            value.set(path.replaceAll(".", "/"), holder);
            holdTemporary(holder);
        }

        return value;
    };

    const evaluateCall = (expression: Extract<Expression, { kind: "call" }>): Value => {
        if (!functions.has(expression.callee)) {
            return evaluateClosureCall(expression);
        }
        const callee = functions.get(expression.callee) as FunctionDeclaration;
        // R36: a generic callee is checked once. At the call, its type parameters have the types the type pass inferred.
        const typeArguments = expression.typeArguments ?? new Map<string, Type>();
        const declaredTypes = new Map(callee.parameters.map((parameter) => [parameter.name, parameter.type]));
        const parameterTypes = new Map(callee.parameters.map((parameter) => [parameter.name, substituteType(parameter.type, typeArguments)]));
        const resultType = substituteType(callee.resultType, typeArguments);
        // R52: the borrows of the arguments end when the call returns. Until then they are held like a value under construction.
        const temporariesBeforeArguments = temporaries.length;
        const argumentValues = new Map<string, Value>();
        for (const [index, argument] of expression.arguments.entries()) {
            const value = evaluateExpression(argument.value);
            for (const holder of value.values()) {
                holdTemporary(holder);
            }
            markReachableUses(value);
            argumentValues.set((callee.parameters[index] as FunctionDeclaration["parameters"][number]).name, value);
        }
        const collectContributions = (paths: string[]): { cells: Set<string>; loans: Loan[]; parents: Set<string>; permits: Set<string>; kinds: Map<string, LoanKind> } => {
            const cells = new Set<string>();
            const loans: Loan[] = [];
            const parents = new Set<string>();
            const kinds = new Map<string, LoanKind>();
            const alternatives: Alternative[] = [];
            for (const path of paths) {
                const pathCells = resolveArrowInCaller(path, argumentValues, parameterTypes, declaredTypes, kinds);
                pathCells.forEach((cell) => cells.add(cell));
                const argumentValue = argumentValues.get(getRoot(path)) as Value;
                loans.push(...listPathKeeps(argumentValue));
                for (const parent of listParents(argumentValue)) {
                    parents.add(parent);
                }
                // R58: the reference may come from any reference inside the argument, and from any of the arrows.
                const origins = [...argumentValue.values()].map((holder): Alternative => ({ cells: listAccessibleCells(holder), permits: holder.permits, holders: state.holders }));
                alternatives.push({ cells: pathCells, permits: mergePermits(origins, overlaps), holders: state.holders });
            }

            return { cells, loans, parents, permits: mergePermits(alternatives, overlaps), kinds };
        };
        // The loan on each target of a reference at `relative` inside a value of `type`. R56: a closure there holds the loans
        // of the captures it came from. A place that it reaches beyond them is read, or written if the closure type writes.
        const listTargetLoans = (type: Type, relative: string, cells: Set<string>, kinds: Map<string, LoanKind>): Loan[] => {
            const positionType = getTypeAtRelative(type, relative);
            if (positionType.kind === "function") {
                const fallback: LoanKind = positionType.writes ? "unique" : "shared";

                return [...cells].map((cell) => ({ kind: kinds.get(cell) ?? fallback, cell }));
            }
            const kind = getAccessAt(type, relative);

            return [...cells].map((cell) => ({ kind, cell }));
        };
        // R22: the place behind a write reference argument may point where the parameter's arrows say.
        // The arrows add targets. They cannot replace the old ones, because the body may store on some paths only.
        for (const parameter of callee.parameters) {
            if (parameter.arrows.length === 0 || parameter.type.kind !== "reference") {
                continue;
            }
            const targetType = substituteType(parameter.type.target, typeArguments);
            const fieldArrows = new Map<string, string[]>();
            for (const arrow of parameter.arrows.filter((candidate) => candidate.field !== null)) {
                fieldArrows.set(arrow.field as string, [...(fieldArrows.get(arrow.field as string) ?? []), arrow.path]);
            }
            const wholePaths = parameter.arrows.filter((candidate) => candidate.field === null).map((arrow) => arrow.path);
            const behindCells = resolveArrowInCaller(`${parameter.name}.*`, argumentValues, parameterTypes, declaredTypes);
            // An arena has no reference paths of its own. What a callee stores into any of its cells goes to `arena.#refs`.
            const referencePaths = targetType.kind === "arena" ? ["#refs"] : listReferencePaths(targetType, structures);
            for (const relative of referencePaths) {
                const fieldPaths = [...fieldArrows].filter(([field]) => relative === field || relative.startsWith(`${field}.`)).flatMap(([, paths]) => paths);
                const contribution = collectContributions([...fieldPaths, ...wholePaths]);
                if (contribution.cells.size === 0) {
                    continue;
                }
                // The stored references may be write references.
                const targetLoans = targetType.kind === "arena" ? [...contribution.cells].map((cell) => ({ kind: "unique" as const, cell })) : listTargetLoans(targetType, relative, contribution.cells, contribution.kinds);
                const added: Holder = { targets: contribution.cells, loans: [...targetLoans, ...contribution.loans], parents: contribution.parents, permits: contribution.permits };
                const stored: Value = new Map([...behindCells].map((cell) => [normalizePath(relative === "" ? cell : `${cell}.${relative}`), added]));
                endPermits(stored);
                addToHolders(stored);
            }
        }
        // R21: every reference in the result points where the result's arrows say.
        const result: Value = new Map();
        for (const relative of listReferencePaths(resultType, structures)) {
            const arrows = callee.resultArrows.filter((arrow) => arrow.field === null || relative === arrow.field || relative.startsWith(`${arrow.field}.`));
            const contribution = collectContributions(arrows.filter((arrow) => !arrow.fresh).map((arrow) => arrow.path));
            // R44: a `new` arrow points at a new place in the arena, named after this call. It overlaps nothing else in the arena.
            const permitSources: Alternative[] = [{ cells: contribution.cells, permits: contribution.permits, holders: state.holders }];
            for (const arrow of arrows.filter((candidate) => candidate.fresh)) {
                const arenas = collectContributions([arrow.path]);
                arenas.cells.forEach((cell) => contribution.cells.add(`${cell}.#c${expression.id}`));
                contribution.loans.push(...arenas.loans);
                arenas.parents.forEach((parent) => contribution.parents.add(parent));
                permitSources.push({ cells: arenas.cells, permits: arenas.permits, holders: state.holders });
            }
            result.set(relative, { targets: contribution.cells, loans: [...listTargetLoans(resultType, relative, contribution.cells, contribution.kinds), ...contribution.loans], parents: contribution.parents, permits: mergePermits(permitSources, overlaps) });
        }
        temporaries.splice(temporariesBeforeArguments);
        if (isChecking) {
            inUse = computeNamesInUse();
        }

        return result;
    };

    if (node.kind === "junction") {
        return state;
    }
    if (node.kind === "tryExit") {
        try {
            node.expressions.forEach(evaluateExpression);
        } catch (error) {
            if (!(error instanceof StopAtTry)) {
                throw error;
            }
        }

        return state;
    }
    if (node.kind === "free") {
        // R1, R10: a place cannot be freed while a reference into it is still in use.
        if (isChecking && context) {
            for (const [holderKey, holder] of state.holders) {
                if (node.names.includes(getRoot(holderKey)) || !inUse.has(holderKey)) {
                    continue;
                }
                const loan = holder.loans.find((candidate) => candidate.kind !== "keep" && node.names.some((freedName) => isWithinInline(candidate.cell, freedName)));
                if (loan) {
                    throw new Rejection("R10", context.findNextUseLine(holderKey), `'${holderKey}' points into '${loan.cell}', which is freed at the end of its block`);
                }
            }
        }
        const exitDescription = describeExit(environment, node);
        for (const hidden of node.abandoned ?? []) {
            // R45, R41: a loop left early does not reach the rest of the drained list, which still owns those elements.
            const listType = (names.get(hidden) as NameInfo).type;
            if (listType.kind === "list" && isOwnerType(listType.element)) {
                reject("R37", `the drain loop is left${exitDescription}, so the elements it did not reach are never consumed`);
            }
        }
        for (const freedName of node.names) {
            // R37: a name must not own a value that must be consumed when its scope ends.
            if (state.owners.has(freedName)) {
                reject("R37", `'${freedName}' may still own its ${formatType((names.get(freedName) as NameInfo).type)} at the end of its scope${exitDescription}. Move, free or close it on every path`);
            }
            state.consumed.delete(freedName);
            state.owners.delete(freedName);
        }

        return state;
    }
    if (node.kind === "drainBind") {
        // R41: each iteration moves one element out of the hidden list. The binding takes over the element's references.
        const element = normalizePath(`${node.hidden}._`);
        markUse(element);
        const value = readValue(new Set([element]));
        state.consumed.delete(node.binding);
        storeValue(new Set([node.binding]), value, (names.get(node.binding) as NameInfo).type);
        if (isOwnerType((names.get(node.binding) as NameInfo).type)) {
            state.owners.add(node.binding);
        }

        return state;
    }
    if (node.kind === "return") {
        const value = evaluateExpression(node.value);
        const declaration = environment.declaration as FunctionDeclaration;
        for (const [relative, holder] of value) {
            const arrows = declaration.resultArrows.filter((arrow) => arrow.field === null || relative === arrow.field || relative.startsWith(`${arrow.field}.`));
            // R24: an arrow allows the places inside the place it names, without following a reference there. Only `.*` at
            // the end of an arrow crosses references, transitively (R55), and the caller resolves the arrow the same way.
            const allowed = arrows.filter((arrow) => !arrow.fresh).flatMap((arrow) => [...resolveArrowInCallee(environment, arrow.path)]);
            // A closure's result may point into its captured places and everything they reach (R34).
            const captured = environment.capturedCells ?? [];
            // R44: under a `new` arrow, the result may point into the places that this body created in the arena: `arena.#<id>`.
            const arenas = arrows.filter((arrow) => arrow.fresh).flatMap((arrow) => [...resolveArrowInCallee(environment, arrow.path)]);
            const isCreatedPlace = (candidate: string): boolean =>
                arenas.some((arena) => {
                    const segment = candidate.startsWith(`${arena}.#`) ? (candidate.slice(arena.length + 1).split(".")[0] as string) : null;

                    return segment !== null && segment !== "#alloc" && segment !== "#refs";
                });
            const target = [...holder.targets].find((candidate) => !allowed.some((place) => isWithinInline(candidate, place)) && !captured.some((place) => isWithin(candidate, place)) && !isCreatedPlace(candidate));
            if (target !== undefined) {
                reject(arenas.length > 0 ? "R44" : "R21", `the result may point into '${target}', which no arrow of '${declaration.name}' allows`);
            }
        }

        return state;
    }
    if (node.kind === "parameterCheck") {
        // R22: every reference that the body can reach in memory outside its frame points where it pointed before, or where
        // an arrow allows. That memory is every place behind a reference that a parameter's value holds: `point.*`, but
        // also `lever.handle.*` inside a `^` or closure parameter, and `writers.*._.*` behind a second reference.
        // Only a holder inside the place behind the parameter's own reference, such as `selection.*.target`, can have an
        // arrow: the caller adds the arrow's targets only there (`evaluateCall`). Every other one keeps its old target.
        const declaration = environment.declaration as FunctionDeclaration;
        const { getPathType: getTypeOfPath } = getPathTools(environment);
        const isStepOut = (segment: string): boolean => segment === "*" || segment === "**";
        for (const [key, holder] of state.holders) {
            // R33: a closure body cannot store a new reference into a captured place. Its signature has no arrows for that.
            if (environment.captures?.has(getRoot(key))) {
                const before = getPathTools(environment).normalizePath(`${key}.*`);
                const target = [...holder.targets].find((candidate) => !isWithinInline(candidate, before));
                if (target !== undefined) {
                    reject("R33", `the closure stores a reference to '${target}' in the captured place '${key}'`);
                }
                continue;
            }
            const [root, ...segments] = key.split(".");
            const parameter = declaration.parameters.find((candidate) => candidate.name === root);
            const firstStepOut = segments.findIndex(isStepOut);
            // A holder inside the parameter's own value ends with the call. R21 checks it if the body returns it.
            if (!parameter || firstStepOut < 0) {
                continue;
            }
            const relative = segments.slice(1).join(".");
            const isBehindParameter = firstStepOut === 0 && !segments.slice(1).some(isStepOut);
            const arrows = isBehindParameter ? parameter.arrows.filter((arrow) => arrow.field === null || relative === arrow.field || relative.startsWith(`${arrow.field}.`)) : [];
            // A callee may link the cells of an arena outside its frame: the caller assumes that any cell may point into the arena.
            const arenas = segments.map((_, index) => [root, ...segments.slice(0, index + 1)].join(".")).filter((prefix, index) => index >= firstStepOut && getTypeOfPath(prefix).kind === "arena");
            const allowed = [getPathTools(environment).normalizePath(`${key}.*`), ...arenas, ...arrows.flatMap((arrow) => [...resolveArrowInCallee(environment, arrow.path)])];
            const target = [...holder.targets].find((candidate) => !allowed.some((place) => isWithinInline(candidate, place)));
            if (target !== undefined) {
                const reason = isBehindParameter ? `which no arrow of '${parameter.name}' allows` : "but it is outside the place behind the parameter's own reference, so no arrow can allow a new target";
                reject("R22", `'${key}' may point into '${target}' after the call, ${reason}`);
            }
        }

        return state;
    }
    const statement = node.statement;
    if (statement.kind === "free" || statement.kind === "close") {
        // R39: `free` and `close` consume the name like a move, and a move is a write (R8, R9).
        const place: Place = { kind: "name", name: statement.name };
        requireNotConsumed(place);
        if (environment.captures?.has(statement.name)) {
            reject("R3", `the closure cannot ${statement.kind} the captured value '${statement.name}'`);
        }
        markUse(statement.name);
        accessCell(statement.name, "write", new Set());
        consumeName(statement.name);

        return state;
    }
    const value = evaluateExpression(statement.value);
    for (const holder of value.values()) {
        holdTemporary(holder);
    }
    if (statement.kind === "expression") {
        // R37: an expression statement cannot drop an owner.
        if (statement.valueType && isOwnerType(statement.valueType)) {
            reject("R37", `the statement drops a ${formatType(statement.valueType)}, which must be consumed`);
        }

        return state;
    }
    if (statement.kind === "append") {
        // R30: growing a list may move its buffer, so `append` is a write to the whole list.
        requireNotConsumed(statement.list);
        if (!isWritablePlace(statement.list)) {
            reject("R2", "append() needs a var list, or a list behind write references only");
        }
        const resolved = resolvePlace(statement.list, "write");
        for (const cell of resolved.cells) {
            accessCell(cell, "write", resolved.via);
            const stored: Value = new Map();
            for (const [relative, holder] of value) {
                mergeIntoValue(stored, normalizePath(relative === "" ? `${cell}._` : `${cell}._.${relative}`), holder);
            }
            stored.forEach((holder, key) => checkSummaryStore(key, holder));
            endPermits(stored);
            addToHolders(stored);
        }

        return state;
    }
    if (statement.kind === "declare") {
        state.consumed.delete(statement.name);
        storeValue(new Set([statement.name]), value, (names.get(statement.name) as NameInfo).type);
        // The hidden list of a `drain` loop gives its elements away, so it owns nothing that must be consumed.
        if (!statement.name.startsWith("__for") && isOwnerType((names.get(statement.name) as NameInfo).type)) {
            state.owners.add(statement.name);
        }

        return state;
    }
    const target = statement.target;
    // R4: an assignment gives a moved name a new value. A path inside a moved name cannot be assigned.
    if (target.kind !== "name") {
        requireNotConsumed(target);
    }
    if (!isWritablePlace(target)) {
        reject("R2", "the target is a val, a field of a val, or behind a read reference");
    }
    // R38: an assignment cannot overwrite an owner. For a name, it is an owner if it may still own its value on some path.
    // A capture lives outside the closure body, which cannot know whether it still owns its value.
    const isLocalName = target.kind === "name" && !environment.captures?.has(target.name);
    if (isLocalName ? state.owners.has(target.name) : isOwnerType(getPlaceType(target))) {
        reject("R38", `the assignment overwrites a ${formatType(getPlaceType(target))}, which must be consumed first. Use replace() instead`);
    }
    const resolved = resolvePlace(target, "write");
    for (const cell of resolved.cells) {
        accessCell(cell, "write", resolved.via);
    }
    if (target.kind === "name") {
        // R4: an assignment revives a moved name.
        state.consumed.delete(target.name);
        if (isOwnerType(getPlaceType(target))) {
            state.owners.add(target.name);
        }
    }
    storeValue(resolved.cells, value, getPlaceType(target));

    return state;
}


function describeExit(environment: Environment, node: Extract<Node, { kind: "free" }>): string {
    if (!node.exit) {
        return "";
    }
    const name = environment.declaration?.name ?? "the program";
    const body = environment.declaration && !environment.captures ? `'${name}'` : name;

    return node.exit === "return" ? `, when ${body} returns on line ${node.line}` : `, when ${body} fails on line ${node.line}`;
}

// Resolves an arrow inside the callee: what a parameter points at is the unknown place `parameter.*`.
// `.*` on a structure at the end means the places that its references point at: `pair.*.start.*` and so on.
// R55: that is transitive: the places that the references inside those places point at, and so on. The summaries of
// R54 keep the set finite.
function resolveArrowInCallee(environment: Environment, path: string): Set<string> {
    const { normalizePath, getPathType } = getPathTools(environment);
    const collectReachable = (start: string[]): Set<string> => {
        const reached = new Set<string>();
        const pending = [...start];
        while (pending.length > 0) {
            const place = pending.pop() as string;
            if (reached.has(place)) {
                continue;
            }
            reached.add(place);
            const type = getPathType(place);
            if (type.kind === "unit" || type.kind === "parameter") {
                continue;
            }
            pending.push(...listReferencePaths(type, environment.structures).map((relative) => normalizePath(`${place}${relative === "" ? "" : `.${relative}`}.*`)));
        }

        return reached;
    };
    const [root, ...segments] = path.split(".");
    let type = (environment.names.get(root as string) as NameInfo).type;
    let current = root as string;
    for (const segment of segments) {
        if (segment === "*" && type.kind === "box") {
            type = type.target;
            current = normalizePath(`${current}.box`);
        } else if (segment !== "*") {
            type = getFieldType(type, segment, environment.structures) as Type;
            current = `${current}.${segment}`;
        } else if (type.kind === "reference" || type.kind === "slice") {
            type = type.kind === "reference" ? type.target : type.element;
            current = normalizePath(`${current}.*`);
        } else if (type.kind === "parameter" || type.kind === "function") {
            // Wherever a value of a type parameter points: its unknown place `value.*`. R56: the same for the captures of a closure.
            return new Set([`${current}.*`]);
        } else {
            return collectReachable(listReferencePaths(type, environment.structures).map((relative) => normalizePath(`${current}${relative === "" ? "" : `.${relative}`}.*`)));
        }
    }

    return new Set([current]);
}

function collectDeclaredNames(statements: Statement[], names: Set<string>): void {
    for (const statement of statements) {
        if (statement.kind === "declare") {
            names.add(statement.name);
        } else if (statement.kind === "for") {
            names.add(statement.binding);
            names.add(`__for${statement.id}`);
            collectDeclaredNames(statement.body, names);
        } else if (statement.kind === "block" || statement.kind === "while") {
            collectDeclaredNames(statement.body, names);
        } else if (statement.kind === "if") {
            collectDeclaredNames(statement.then, names);
            collectDeclaredNames(statement.otherwise ?? [], names);
        } else if (statement.kind === "match") {
            for (const arm of statement.arms) {
                names.add(arm.binding);
                collectDeclaredNames(arm.body, names);
            }
        }
    }
}

function findClosureCaptures(environment: Environment, closure: Extract<Expression, { kind: "closure" }>): Map<string, CaptureMode> {
    const inside = new Set(closure.parameters.map((parameter) => parameter.name));
    collectDeclaredNames(closure.body, inside);
    const isOuter = (name: string): boolean => environment.names.has(name) && !inside.has(name) && !environment.functions.has(name);
    const writesWhenCalled = (name: string): boolean => {
        const type = environment.names.get(name)?.type;

        return (type?.kind === "function" && type.writes) || (type?.kind === "reference" && type.access === "write" && type.target.kind === "function");
    };

    return findCapturedPlaces(closure, isOuter, writesWhenCalled);
}

// A captured path such as `stats.hits` or `counter.*` as a place. `*` follows a reference or enters a box.
function parseCapturedPath(path: string): Place {
    const [root, ...segments] = path.split(".");
    let place: Place = { kind: "name", name: root as string };
    for (const segment of segments) {
        place = segment === "*" ? { kind: "dereference", of: place } : { kind: "field", of: place, field: segment };
    }

    return place;
}

// The cell of a captured path in the closure body, where its root stands for an unknown outer value: `*` on a box is `box`.
function findCapturedCell(environment: Environment, path: string): string {
    const [root, ...segments] = path.split(".");
    let type = (environment.names.get(root as string) as NameInfo).type;
    let cell = root as string;
    for (const segment of segments) {
        if (segment === "*" && type.kind === "box") {
            type = type.target;
            cell = `${cell}.box`;
        } else if (segment === "*") {
            type = type.kind === "reference" ? type.target : { kind: "unit" };
            cell = `${cell}.*`;
        } else {
            type = getFieldType(type, segment, environment.structures) ?? { kind: "unit" };
            cell = `${cell}.${segment}`;
        }
    }

    return getPathTools(environment).normalizePath(cell);
}

// Finds every closure literal, also inside function bodies and other closures.
function collectClosures(program: Program): Extract<Expression, { kind: "closure" }>[] {
    const closures: Extract<Expression, { kind: "closure" }>[] = [];
    const visitPlace = (place: Place): void => {
        if (place.kind === "index") {
            visitExpression(place.index);
        }
        if (place.kind !== "name") {
            visitPlace(place.of);
        }
    };
    const visitExpression = (expression: Expression): void => {
        switch (expression.kind) {
            case "add":
                visitExpression(expression.left);
                visitExpression(expression.right);
                return;
            case "place":
            case "borrow":
            case "items":
                visitPlace(expression.place);
                return;
            case "structure":
                expression.fields.forEach((field) => visitExpression(field.value));
                return;
            case "box":
                visitExpression(expression.value);
                return;
            case "list":
                expression.elements.forEach(visitExpression);
                return;
            case "call":
                expression.arguments.forEach((argument) => visitExpression(argument.value));
                return;
            case "size":
                visitPlace(expression.place);
                return;
            case "replace":
                visitPlace(expression.place);
                visitExpression(expression.value);
                return;
            case "create":
                visitPlace(expression.arena);
                visitExpression(expression.value);
                return;
            case "variant":
                visitExpression(expression.value);
                return;
            case "try":
                visitExpression(expression.call);
                return;
            case "open":
            case "arena":
                return;
            case "closure":
                closures.push(expression);
                visitStatements(expression.body);
                if (expression.result) {
                    visitExpression(expression.result);
                }
                return;
            case "literal":
                return;
        }
    };
    const visitStatements = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare":
                case "expression":
                    visitExpression(statement.value);
                    break;
                case "assign":
                    visitPlace(statement.target);
                    visitExpression(statement.value);
                    break;
                case "append":
                    visitPlace(statement.list);
                    visitExpression(statement.value);
                    break;
                case "for":
                    visitExpression(statement.iterable);
                    visitStatements(statement.body);
                    break;
                case "block":
                case "while":
                    visitStatements(statement.body);
                    break;
                case "if":
                    visitStatements(statement.then);
                    visitStatements(statement.otherwise ?? []);
                    break;
                case "return":
                    if (statement.value) {
                        visitExpression(statement.value);
                    }
                    break;
                case "match":
                    visitPlace(statement.place);
                    statement.arms.forEach((arm) => visitStatements(arm.body));
                    break;
            }
        }
    };
    for (const declaration of program.functions) {
        visitStatements(declaration.body);
        if (declaration.result) {
            visitExpression(declaration.result);
        }
    }
    visitStatements(program.body);

    return closures;
}

// R53: a closure body is checked like a function body. Each captured path stands for an unknown outer place, like a
// parameter: the root of the path is a parameter of its declared type, and the body reaches the place through it.
// The body reaches nothing else of the root, because `findCapturedPlaces` lists every place it uses.
function checkClosure(environment: Environment, closure: Extract<Expression, { kind: "closure" }>): CheckResult {
    const capturedPaths = [...findClosureCaptures(environment, closure).keys()];
    const captures = new Set(capturedPaths.map(getRoot));
    const declaration: FunctionDeclaration = {
        name: `the closure on line ${closure.line}`,
        typeParameters: [],
        parameters: closure.parameters.map((parameter) => ({ name: parameter.name, owned: false, type: parameter.type, arrows: [] })),
        resultType: { kind: "unit" },
        resultArrows: [],
        body: closure.body,
        result: closure.result,
        fallible: false,
        line: closure.line,
        resultLine: closure.endLine,
        endLine: closure.endLine,
    };
    const closureEnvironment: Environment = { ...environment, declaration, captures, capturedCells: capturedPaths.map((path) => findCapturedCell(environment, path)) };
    const capturedParameters: FunctionDeclaration = {
        ...declaration,
        parameters: [...declaration.parameters, ...[...captures].map((name) => ({ name, owned: false, type: (environment.names.get(name) as NameInfo).type, arrows: [] }))],
    };

    // A closure parameter is passed by value without '^', so the closure body owns it. A capture is not owned by the body.
    const owned = closure.parameters.map((parameter) => parameter.name);

    return checkUnit(closureEnvironment, buildGraph(closure.body, declaration, environment.names), createParameterState(closureEnvironment, capturedParameters, owned));
}

// Inside a function, every reference that a parameter can reach points at an unknown place of its own.
// `owned` names the parameters whose values the body owns: the `^` parameters of a function.
function createParameterState(environment: Environment, declaration: FunctionDeclaration, owned: string[]): State {
    const holders = new Map<string, Holder>();
    const { normalizePath } = getPathTools(environment);
    // R54: a step into a recursive type ends in a summary. The summary holds references to itself, and the expansion
    // stops at a place it has expanded before.
    const expanded = new Set<string>();
    const expand = (path: string, type: Type): void => {
        if (expanded.has(path)) {
            return;
        }
        expanded.add(path);
        // A summary has the type of the place it repeats, so `inner` is the type of the normalized path too.
        const follow = (segment: string, inner: Type): void => expand(normalizePath(`${path}.${segment}`), inner);
        if (type.kind === "reference" || type.kind === "slice") {
            holders.set(path, { targets: new Set([normalizePath(`${path}.*`)]), loans: [], parents: new Set(), permits: new Set() });
            follow("*", type.kind === "reference" ? type.target : type.element);
        } else if (type.kind === "box") {
            follow("box", type.target);
        } else if (type.kind === "parameter" || type.kind === "function") {
            // A value of a type parameter may be a reference. Wherever it points is the unknown place `path.*`.
            // R56: wherever the captures of a closure point is the unknown place `path.*` too.
            holders.set(path, { targets: new Set([`${path}.*`]), loans: [], parents: new Set(), permits: new Set() });
        } else if (type.kind === "list") {
            follow("_", type.element);
        } else if (type.kind === "structure") {
            for (const field of (environment.structures.get(type.name) as { fields: { name: string; type: Type }[] }).fields) {
                expand(`${path}.${field.name}`, field.type);
            }
        }
    };
    for (const parameter of declaration.parameters) {
        expand(parameter.name, parameter.type);
    }
    // R37: an owned parameter must be consumed by the end of the body.
    const owners = declaration.parameters.filter((parameter) => owned.includes(parameter.name) && mustConsume(parameter.type, environment.structures, environment.explicitFrees)).map((parameter) => parameter.name);

    return { holders, consumed: new Set(), owners: new Set(owners) };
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
    const { names, structures, functions, arenaSites } = typeResult;
    const base = { names, structures, functions, arenaSites, explicitFrees: program.explicitFrees };
    for (const declaration of program.functions) {
        const environment: Environment = { ...base, declaration };
        const owned = declaration.parameters.filter((parameter) => parameter.owned).map((parameter) => parameter.name);
        const result = checkUnit(environment, buildGraph(declaration.body, declaration, names), createParameterState(environment, declaration, owned));
        if (!result.accepted) {
            return result;
        }
    }

    for (const closure of collectClosures(program)) {
        const result = checkClosure({ ...base, declaration: null }, closure);
        if (!result.accepted) {
            return result;
        }
    }

    return checkUnit({ ...base, declaration: null }, buildGraph(program.body, null, names), { holders: new Map(), consumed: new Set(), owners: new Set() });
}

// The fixpoint in `checkUnit` terminates because the state before a node only grows, and every path in a state comes from
// a finite set. So a state can grow only a finite number of times. The set:
// 1. A place of the program, with every recursion summarized (R54). Each segment is a step that the type before it has.
// 2. Behind a closure, a value of a type parameter or an arena, the checker knows no types. There, a path is finite only
//    because no path has more than `maxPathSegments` segments.
// A path outside the set shows a bug in the checker. Such a path can grow on every pass through a loop, and then each pass
// changes the state again (see "A checker that did not terminate" in FINDINGS.md).
function createPathGuard(environment: Environment): (state: State) => void {
    const { names, structures, arenaSites } = environment;
    const { normalizePath } = getPathTools(environment);
    const checked = new Set<string>();
    const requirePlace = (path: string): void => {
        if (checked.has(path)) {
            return;
        }
        const [root, ...segments] = path.split(".");
        let type = names.get(root as string)?.type;
        if (type === undefined) {
            throw new Error(`internal: the state holds the path '${path}' of an unknown name`);
        }
        for (const segment of segments) {
            if (type.kind === "function" || type.kind === "parameter" || type.kind === "arena") {
                break;
            }
            if (!isTypedStep(type, segment, structures)) {
                throw new Error(`internal: the state holds the path '${path}', but the type ${formatType(type)} has no step '${segment}'`);
            }
            type = stepType(type, segment, structures, arenaSites);
        }
        if (segments.length + 1 > maxPathSegments || normalizePath(path) !== path) {
            throw new Error(`internal: the state holds the path '${path}', which is too long or not normalized (R54)`);
        }
        checked.add(path);
    };

    return (state: State): void => {
        for (const [key, holder] of state.holders) {
            requirePlace(key);
            holder.targets.forEach(requirePlace);
            holder.loans.forEach((loan) => requirePlace(loan.cell));
            holder.parents.forEach(requirePlace);
            holder.permits.forEach(requirePlace);
        }
    };
}

function checkUnit(environment: Environment, graph: { nodes: Node[]; entry: number }, initialState: State): CheckResult {
    const { nodes, entry } = graph;
    const inStates: (State | undefined)[] = nodes.map(() => undefined);
    inStates[entry] = initialState;
    const worklist = [entry];
    const requireFinitePaths = createPathGuard(environment);
    const { overlaps } = getPathTools(environment);
    // The analysis must terminate. A program that needs more steps than this shows a bug in the checker, not a slow program.
    let remainingSteps = 200_000;
    while (worklist.length > 0) {
        remainingSteps -= 1;
        if (remainingSteps < 0) {
            throw new Error("internal: the fixpoint over states did not converge");
        }
        const index = worklist.pop() as number;
        const node = nodes[index] as Node;
        const outState = executeNode(environment, node, inStates[index] as State, "propagate", [], null);
        requireFinitePaths(outState);
        for (const successor of node.successors) {
            const previous = inStates[successor];
            const merged = previous ? mergeStates(previous, outState, overlaps) : cloneState(outState);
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
            executeNode(environment, node, inState, "record", uses, null);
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

    // On one line, the end of a scope comes after the statements, so a statement's own error is reported first.
    const isScopeEnd = (index: number): number => ((nodes[index] as Node).kind === "free" ? 1 : 0);
    const order = nodes.map((_, index) => index).sort((left, right) => (nodes[left] as Node).line - (nodes[right] as Node).line || isScopeEnd(left) - isScopeEnd(right) || left - right);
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
            executeNode(environment, nodes[index] as Node, inState, "check", [], context);
        }
    } catch (error) {
        if (error instanceof Rejection) {
            return { accepted: false, rule: error.rule, line: error.line, message: error.message };
        }
        throw error;
    }

    return { accepted: true };
}
