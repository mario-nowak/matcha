import type { Expression, Place, Statement } from "./ast.ts";
import type { CaptureMode } from "./types.ts";

// Slice 15: a closure captures the places it uses, not whole names. A place is a path: `stats.hits`, `counter.*`,
// `line.from.x`. `*` follows a reference or enters a box. An index ends the path: `values[0]` captures `values`.
// A place that lies inside another captured place is left out, and the outer place gets the stronger mode.
// `[^name]` still moves the whole name in.
export function findCapturedPlaces(closure: Extract<Expression, { kind: "closure" }>, isOuter: (name: string) => boolean, writesWhenCalled: (name: string) => boolean): Map<string, CaptureMode> {
    const found = new Map<string, CaptureMode>();
    const strength: Record<CaptureMode, number> = { read: 0, write: 1, move: 2 };
    const note = (path: string, mode: CaptureMode): void => {
        if (!isOuter(getRoot(path))) {
            return;
        }
        const existing = found.get(path);
        if (!existing || strength[mode] > strength[existing]) {
            found.set(path, mode);
        }
    };
    const visitPlace = (place: Place, mode: "read" | "write"): void => {
        visitIndexes(place);
        note(formatCapturedPath(place), mode);
    };
    const visitIndexes = (place: Place): void => {
        if (place.kind === "index") {
            visitExpression(place.index);
        }
        if (place.kind !== "name") {
            visitIndexes(place.of);
        }
    };
    const visitExpression = (expression: Expression): void => {
        switch (expression.kind) {
            case "literal":
            case "open":
            case "hidden":
                return;
            case "add":
                visitExpression(expression.left);
                visitExpression(expression.right);
                return;
            case "place":
            case "size":
                visitPlace(expression.place, "read");
                return;
            case "borrow":
            case "items":
                visitPlace(expression.place, expression.access);
                return;
            case "structure":
                expression.fields.forEach((field) => visitExpression(field.value));
                return;
            case "box":
            case "variant":
                visitExpression(expression.value);
                return;
            case "list":
                expression.elements.forEach(visitExpression);
                return;
            case "call":
                note(expression.callee, writesWhenCalled(expression.callee) ? "write" : "read");
                expression.arguments.forEach((argument) => visitExpression(argument.value));
                return;
            case "closure":
                for (const [path, mode] of findCapturedPlaces(expression, isOuter, writesWhenCalled)) {
                    note(path, mode === "read" ? "read" : "write");
                }
                return;
            case "replace":
                visitExpression(expression.value);
                visitPlace(expression.place, "write");
                return;
            case "create":
                visitExpression(expression.value);
                visitPlace(expression.owner, "read");
                return;
            case "try":
                visitExpression(expression.call);
                return;
        }
    };
    // `free`, `close` and `drain` move the whole name. A closure body cannot move a captured value out (R33).
    const visitRelease = (statement: Extract<Statement, { kind: "free" | "close" }>): void => {
        note(statement.name, "write");
    };
    const visitStatements = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare":
                case "expression":
                    visitExpression(statement.value);
                    break;
                case "assign":
                    visitExpression(statement.value);
                    visitPlace(statement.target, "write");
                    break;
                case "append":
                    visitExpression(statement.value);
                    visitPlace(statement.list, "write");
                    break;
                case "for":
                    if (statement.drain && statement.iterable.kind === "place") {
                        visitPlace(statement.iterable.place, "write");
                    } else {
                        visitExpression(statement.iterable);
                    }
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
                case "free":
                case "close":
                    visitRelease(statement);
                    break;
                case "defer":
                    visitRelease(statement.statement);
                    break;
                case "return":
                    if (statement.value) {
                        visitExpression(statement.value);
                    }
                    break;
                case "fail":
                    break;
                case "match":
                    visitPlace(statement.place, statement.access);
                    statement.arms.forEach((arm) => visitStatements(arm.body));
                    break;
            }
        }
    };
    visitStatements(closure.body);
    if (closure.result) {
        visitExpression(closure.result);
    }
    for (const name of closure.moves) {
        found.set(name, "move");
    }

    return collapseNestedPlaces(found, strength);
}

// Whether a call of the closure writes something that the closure holds. A value that was moved in counts too: after
// `[^w] () => { w.* = 1; }`, each call writes through `w`.
export function writesCaptures(closure: Extract<Expression, { kind: "closure" }>, isOuter: (name: string) => boolean, writesWhenCalled: (name: string) => boolean): boolean {
    return [...findCapturedPlaces({ ...closure, moves: [] }, isOuter, writesWhenCalled).values()].includes("write");
}

// A path such as `stats.hits` or `counter.*`. An index ends the path, because the checker cannot tell indexes apart.
export function formatCapturedPath(place: Place): string {
    return buildCapturedPath(place).path;
}

// `ended` says that an index stopped the path, so nothing after it belongs to the path: `s[0].x` gives `s`.
function buildCapturedPath(place: Place): { path: string; ended: boolean } {
    if (place.kind === "name") {
        return { path: place.name, ended: false };
    }
    const inner = buildCapturedPath(place.of);
    if (inner.ended || place.kind === "index") {
        return { path: inner.path, ended: true };
    }

    return { path: place.kind === "field" ? `${inner.path}.${place.field}` : `${inner.path}.*`, ended: false };
}

function getRoot(path: string): string {
    return path.split(".")[0] as string;
}

function isInside(path: string, container: string): boolean {
    return path !== container && path.startsWith(`${container}.`);
}

function collapseNestedPlaces(found: Map<string, CaptureMode>, strength: Record<CaptureMode, number>): Map<string, CaptureMode> {
    const result = new Map<string, CaptureMode>();
    for (const [path, mode] of found) {
        if ([...found.keys()].some((other) => isInside(path, other))) {
            continue;
        }
        let strongest = mode;
        for (const [other, otherMode] of found) {
            if (isInside(other, path) && strength[otherMode] > strength[strongest]) {
                strongest = otherMode;
            }
        }
        result.set(path, strongest);
    }

    return result;
}
