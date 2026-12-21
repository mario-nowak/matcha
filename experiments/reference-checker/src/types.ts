import { formatType, intType, isSameType, substituteType, type Expression, type FunctionDeclaration, type Parameter, type Place, type Program, type Statement, type StructureDeclaration, type Type } from "./ast.ts";
import { findCapturedPlaces } from "./captures.ts";

export type NameInfo = { type: Type; mutable: boolean; line: number };

export type Structures = Map<string, StructureDeclaration>;
export type Functions = Map<string, FunctionDeclaration>;

export type TypeResult =
    // `arenaSites`: the type of the new place in an arena for each `create` site (`#<id>`) and each call with a `new` arrow (`#c<id>`).
    | { ok: true; names: Map<string, NameInfo>; structures: Structures; functions: Functions; arenaSites: Map<string, Type> }
    | { ok: false; line: number; message: string };

// R3, R18: a type moves instead of copying if it is a write reference or a `moving structure`.
export function isMovingType(type: Type, structures: Structures): boolean {
    if (type.kind === "reference") {
        return type.access === "write";
    }
    if (type.kind === "structure") {
        return structures.get(type.name)?.moving ?? false;
    }

    if (type.kind === "function") {
        // A closure that writes a capture holds a write reference, and one that owns moved values owns them.
        return type.writes || type.owns;
    }
    if (type.kind === "parameter") {
        // R35: a value of a type parameter may only be moved, unless the parameter is `Copyable`.
        return !type.copyable;
    }

    return type.kind === "box" || type.kind === "list" || type.kind === "file" || type.kind === "arena" || (type.kind === "slice" && type.access === "write");
}

// R40: a file sits only in a local, a parameter, a result or a list. References to it do not contain it.
// R54: a structure that holds itself through a box or a list adds nothing new the second time, so the search stops there.
export function containsFile(type: Type, structures: Structures, visited = new Set<string>()): boolean {
    switch (type.kind) {
        case "file":
            return true;
        case "list":
            return containsFile(type.element, structures, visited);
        case "box":
            return containsFile(type.target, structures, visited);
        case "structure":
            if (visited.has(type.name)) {
                return false;
            }
            visited.add(type.name);

            return (structures.get(type.name)?.fields ?? []).some((field) => containsFile(field.type, structures, visited));
        default:
            return false;
    }
}

// R37: a value owns memory if freeing it frees heap memory. A value of an unmarked type parameter may be such a value.
export function ownsMemory(type: Type, structures: Structures, visited = new Set<string>()): boolean {
    switch (type.kind) {
        case "box":
        case "list":
        case "arena":
            return true;
        case "function":
            return type.owns;
        case "parameter":
            return !type.copyable;
        case "structure":
            if (visited.has(type.name)) {
                return false;
            }
            visited.add(type.name);

            return (structures.get(type.name)?.fields ?? []).some((field) => ownsMemory(field.type, structures, visited));
        default:
            return false;
    }
}

// R37: an owner must be consumed before its scope ends. Files always, memory only with `explicit frees;`.
export function mustConsume(type: Type, structures: Structures, explicitFrees: boolean): boolean {
    return containsFile(type, structures) || (explicitFrees && ownsMemory(type, structures));
}

export type CaptureMode = "read" | "write" | "move";

function getPlaceRoot(place: Place): string {
    return place.kind === "name" ? place.name : getPlaceRoot(place.of);
}

// R31: a closure captures every outer name it uses. It captures with `&` a name it writes, and with `*` a name it only reads.
// `isOuter` says whether a name belongs to the code around the closure. `writesWhenCalled` says whether calling a name writes it.
export function findCaptures(closure: Extract<Expression, { kind: "closure" }>, isOuter: (name: string) => boolean, writesWhenCalled: (name: string) => boolean): Map<string, CaptureMode> {
    const captures = new Map<string, CaptureMode>();
    const note = (name: string, mode: "read" | "write"): void => {
        if (!isOuter(name) || captures.get(name) === "write" || captures.get(name) === "move") {
            return;
        }
        captures.set(name, mode);
    };
    const visitPlace = (place: Place, mode: "read" | "write"): void => {
        note(getPlaceRoot(place), mode);
        if (place.kind === "index") {
            visitExpression(place.index);
        }
        if (place.kind !== "name") {
            visitInner(place.of);
        }
    };
    const visitInner = (place: Place): void => {
        if (place.kind === "index") {
            visitExpression(place.index);
        }
        if (place.kind !== "name") {
            visitInner(place.of);
        }
    };
    const visitExpression = (expression: Expression): void => {
        switch (expression.kind) {
            case "literal":
                return;
            case "add":
                visitExpression(expression.left);
                visitExpression(expression.right);
                return;
            case "place":
                visitPlace(expression.place, "read");
                return;
            case "borrow":
                visitPlace(expression.place, expression.access);
                return;
            case "items":
                visitPlace(expression.place, expression.access);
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
                note(expression.callee, writesWhenCalled(expression.callee) ? "write" : "read");
                expression.arguments.forEach((argument) => visitExpression(argument.value));
                return;
            case "closure":
                for (const [name, mode] of findCaptures(expression, isOuter, writesWhenCalled)) {
                    note(name, mode === "read" ? "read" : "write");
                }
                return;
            case "open":
            case "arena":
                return;
            case "size":
                visitPlace(expression.place, "read");
                return;
            case "replace":
                visitExpression(expression.value);
                visitPlace(expression.place, "write");
                return;
            case "create":
                visitExpression(expression.value);
                visitPlace(expression.arena, "read");
                return;
            case "variant":
                visitExpression(expression.value);
                return;
            case "try":
                visitExpression(expression.call);
                return;
        }
    };
    // `free`, `close` and `drain` move the name. A closure body cannot move a captured value out, so the checker rejects it.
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
                case "match":
                    visitPlace(statement.place, statement.access);
                    statement.arms.forEach((arm) => visitStatements(arm.body));
                    break;
            }
        }
    };
    for (const name of closure.moves) {
        captures.set(name, "move");
    }
    visitStatements(closure.body);
    if (closure.result) {
        visitExpression(closure.result);
    }

    return captures;
}

// The type one path segment further: `*` follows a reference, `box` enters the value a box owns, anything else is a field.
// In an arena, `#<id>` and `#c<id>` are new places (R43, R44). Any other segment in an arena is a cell the checker cannot name.
// R54: a summary segment such as `**` or `box**` has the type of the step it repeats.
export function stepType(type: Type, segment: string, structures: Structures, arenaSites?: Map<string, Type>): Type {
    if (segment.endsWith("**")) {
        return stepType(type, segment === "**" ? "*" : segment.slice(0, -2), structures, arenaSites);
    }
    if (type.kind === "arena") {
        return arenaSites?.get(segment) ?? { kind: "unit" };
    }
    if (segment === "*" && type.kind === "reference") {
        return type.target;
    }
    if (segment === "box" && type.kind === "box") {
        return type.target;
    }
    if (segment === "*" && type.kind === "slice") {
        return type.element;
    }
    if (segment === "_" && type.kind === "list") {
        return type.element;
    }

    // A closure has no visible fields. Its captures sit at `closure.name` but have no type here.
    return getFieldType(type, segment, structures) ?? { kind: "unit" };
}

// The steps that leave a value's own memory, or enter memory a value owns on the heap: `*` follows a reference or a
// slice, `box` enters a box, `_` enters the elements of a list. Only these steps can close a cycle of types (R54).
type IndirectionKind = "*" | "box" | "_";

function getIndirectionKind(type: Type, segment: string): IndirectionKind | null {
    const base = segment === "**" ? "*" : segment.endsWith("**") ? segment.slice(0, -2) : segment;
    if (base === "*" && (type.kind === "reference" || type.kind === "slice")) {
        return "*";
    }
    if (base === "box" && type.kind === "box") {
        return "box";
    }
    if (base === "_" && type.kind === "list") {
        return "_";
    }

    return null;
}

// Whether `segment` is a step that a value of this type has: a field or a case, `*`, `box`, `_`, or a summary of one of them.
export function isTypedStep(type: Type, segment: string, structures: Structures): boolean {
    return getIndirectionKind(type, segment) !== null || getFieldType(type, segment, structures) !== undefined;
}

// No place of a program needs a path this long: R54 summarizes every recursion, so a path only grows with the nesting of
// its types. A longer path shows a bug in the checker that could make a path grow without end, and with it a search over
// paths or the fixpoint over states (see "A checker that did not terminate" in FINDINGS.md).
export const maxPathSegments = 64;

// R54: a summary segment stands for one or more repetitions of its step: `**` for references, `box**` and `_**` inline.
export function isSummarySegment(segment: string): boolean {
    return segment.endsWith("**");
}

function getSummarySegment(kind: IndirectionKind): string {
    return kind === "*" ? "**" : `${kind}**`;
}

const inlineRecursion = new WeakMap<Structures, Map<string, boolean>>();

// R54: a type is inline-recursive if a value of it can hold another value of it in its own memory, through boxes and lists.
export function isInlineRecursive(type: Type, structures: Structures): boolean {
    const cache = inlineRecursion.get(structures) ?? new Map<string, boolean>();
    inlineRecursion.set(structures, cache);
    const key = formatType(type);
    const cached = cache.get(key);
    if (cached !== undefined) {
        return cached;
    }
    const visited = new Set<string>();
    const listInlineParts = (current: Type): Type[] => {
        switch (current.kind) {
            case "box":
                return [current.target];
            case "list":
                return [current.element];
            case "structure":
                return (structures.get(current.name)?.fields ?? []).map((field) => field.type);
            default:
                return [];
        }
    };
    const pending = listInlineParts(type);
    let result = false;
    while (pending.length > 0 && !result) {
        const current = pending.pop() as Type;
        const currentKey = formatType(current);
        if (currentKey === key) {
            result = true;
        } else if (!visited.has(currentKey)) {
            visited.add(currentKey);
            pending.push(...listInlineParts(current));
        }
    }
    cache.set(key, result);

    return result;
}

// R54: keeps a path finite where it runs through a recursive type. `root` is the type of the path's first place.
// 1. A step through a reference that enters a type that already occurs earlier on the path becomes the summary `**`.
//    It stands for that place and every place of the same type behind it, as in `node.*.next.Next.**`.
// 2. A step into a box or a list that enters an inline-recursive type becomes the summary `box**` or `_**` right away.
//    A value of such a type can move anywhere, so its summary must not depend on how deep the value sits.
// 3. A step that enters the type of a summary earlier on the path ends in that summary: the deeper part is the summary
//    itself. An inline summary only takes steps that stay in its own memory, without a reference step in between.
export function normalizeSegments(root: Type, segments: string[], structures: Structures, arenaSites?: Map<string, Type>): string[] {
    const output: string[] = [];
    // `types[i]` is the type of the place that the first `i` output segments name.
    const types: Type[] = [root];
    for (const segment of segments) {
        const current = types[types.length - 1] as Type;
        const kind = getIndirectionKind(current, segment);
        if (kind === null) {
            output.push(segment);
            types.push(stepType(current, segment, structures, arenaSites));
            continue;
        }
        const entered = stepType(current, kind, structures, arenaSites);
        const summary = getSummarySegment(kind);
        let absorbedAt = -1;
        for (let index = output.length - 1; index >= 0; index -= 1) {
            const earlier = output[index] as string;
            if (kind !== "*" && (earlier === "*" || earlier === "**")) {
                break;
            }
            if (earlier === summary && isSameType(types[index + 1] as Type, entered)) {
                absorbedAt = index;
                break;
            }
        }
        if (absorbedAt >= 0) {
            output.length = absorbedAt + 1;
            types.length = absorbedAt + 2;
            continue;
        }
        const isRepeated = kind === "*" ? types.some((earlier) => isSameType(earlier, entered)) : isInlineRecursive(entered, structures);
        output.push(isSummarySegment(segment) || isRepeated ? summary : kind);
        types.push(entered);
    }
    if (output.length > maxPathSegments) {
        throw new Error(`internal: a path has more than ${maxPathSegments} segments: ${output.join(".")}`);
    }

    return output;
}

// The paths inside a value of this type that hold references, relative to the value. "" is the value itself.
// R54: a path into a recursive type ends in a summary, so the list stays finite.
export function listReferencePaths(type: Type, structures: Structures, prefix = ""): string[] {
    const paths: string[] = [];
    const visited = new Set<string>();
    const visit = (segments: string[], current: Type): void => {
        const key = segments.join(".");
        if (visited.has(key)) {
            return;
        }
        visited.add(key);
        // A value of a type parameter may be a reference, so it counts as one. R56: so does a closure, whose captures
        // point outside it.
        if (current.kind === "reference" || current.kind === "parameter" || current.kind === "slice" || current.kind === "function") {
            paths.push(key);
            return;
        }
        const steps = current.kind === "box" ? ["box"] : current.kind === "list" ? ["_"] : current.kind === "structure" ? (structures.get(current.name) as StructureDeclaration).fields.map((field) => field.name) : [];
        for (const step of steps) {
            const next = normalizeSegments(type, [...segments, step], structures);
            // A shorter path ended in a summary that the search has already entered.
            if (next.length > segments.length) {
                visit(next, stepType(current, next[next.length - 1] as string, structures));
            }
        }
    };
    visit([], type);

    return paths.map((path) => (prefix === "" ? path : path === "" ? prefix : `${prefix}.${path}`));
}

export function getFieldType(type: Type, field: string, structures: Structures): Type | undefined {
    if (type.kind !== "structure") {
        return undefined;
    }

    return structures.get(type.name)?.fields.find((candidate) => candidate.name === field)?.type;
}

// A closure type says whether a closure writes its captures and whether it owns moved values. A value can go into a
// place only if the place's type allows at least what the value does, or the place's type would hide it (R32, R37).
function isAssignable(expected: Type, actual: Type): boolean {
    if (!isSameType(expected, actual)) {
        return false;
    }
    if (expected.kind === "function" && actual.kind === "function") {
        return (expected.owns || !actual.owns) && (expected.writes || !actual.writes);
    }
    if ((expected.kind === "list" && actual.kind === "list") || (expected.kind === "slice" && actual.kind === "slice")) {
        return isAssignable(expected.element, actual.element);
    }
    if (expected.kind === "box" && actual.kind === "box") {
        return isAssignable(expected.target, actual.target);
    }

    return true;
}

function mentionsTypeParameter(type: Type): boolean {
    switch (type.kind) {
        case "parameter":
            return true;
        case "reference":
        case "box":
            return mentionsTypeParameter(type.target);
        case "list":
        case "slice":
            return mentionsTypeParameter(type.element);
        case "function":
            return type.parameters.some(mentionsTypeParameter) || mentionsTypeParameter(type.result);
        default:
            return false;
    }
}

// The body that the type pass is in. `returns` collects the `return` statements before the final one (R45).
type Body = { kind: "program" | "function" | "closure"; name: string; fallible: boolean; returns: { type: Type; line: number }[] };

export function isUnion(type: Type, structures: Structures): boolean {
    return type.kind === "structure" && (structures.get(type.name)?.union ?? false);
}

class TypeError extends Error {
    readonly line: number;

    constructor(line: number, message: string) {
        super(message);
        this.line = line;
    }
}

export function checkTypes(program: Program): TypeResult {
    const names = new Map<string, NameInfo>();
    const structures: Structures = new Map();
    const functions: Functions = new Map();
    const arenaSites = new Map<string, Type>();
    const scopes: Set<string>[] = [new Set()];
    const bodies: Body[] = [{ kind: "program", name: "the program", fallible: true, returns: [] }];
    // R47: the calls that stand directly under a `try`.
    const triedCalls = new Set<Expression>();
    // The checker models an error exit only in expressions that a statement evaluates, not inside an index of a place.
    let indexDepth = 0;

    const getBody = (): Body => bodies[bodies.length - 1] as Body;

    // R47: `fail;` and `try` need a function declared with `!`, or the top level of the program.
    const checkCanFail = (what: string, line: number): void => {
        const body = getBody();
        if (body.kind === "closure") {
            throw new TypeError(line, `R47: a closure cannot fail, so it cannot use '${what}'`);
        }
        if (!body.fallible) {
            throw new TypeError(line, `R47: '${what}' needs a function declared with '!', but '${body.name}' is not`);
        }
    };

    // R45: every `return` before the final one gives the result type too.
    const checkReturns = (body: Body, resultType: Type): void => {
        for (const returned of body.returns) {
            if (!isSameType(returned.type, resultType)) {
                throw new TypeError(returned.line, `'${body.name}' must return ${formatType(resultType)}, found ${formatType(returned.type)}`);
            }
        }
    };

    const isVisible = (name: string): boolean => scopes.some((scope) => scope.has(name));

    const getPlaceType = (place: Place, line: number): Type => {
        if (place.kind === "name") {
            const info = names.get(place.name);
            if (!info || !isVisible(place.name)) {
                throw new TypeError(line, `unknown name '${place.name}'`);
            }

            return info.type;
        }
        const inner = getPlaceType(place.of, line);
        if (place.kind === "index") {
            if (inner.kind !== "slice") {
                throw new TypeError(line, `cannot index a value of type ${formatType(inner)}. Take a slice with items() first`);
            }
            indexDepth += 1;
            const indexType = getExpressionType(place.index, line);
            indexDepth -= 1;
            if (indexType.kind !== "int") {
                throw new TypeError(line, "an index must be an int");
            }

            return inner.element;
        }
        if (place.kind === "field") {
            if (isUnion(inner, structures)) {
                throw new TypeError(line, `R49: the case '${place.field}' of ${formatType(inner)} can only be reached through match`);
            }
            const fieldType = getFieldType(inner, place.field, structures);
            if (!fieldType) {
                throw new TypeError(line, `${formatType(inner)} has no field '${place.field}'`);
            }

            return fieldType;
        }
        if (inner.kind !== "reference" && inner.kind !== "box") {
            throw new TypeError(line, `cannot follow a value of type ${formatType(inner)}`);
        }

        return inner.target;
    };

    const getExpressionType = (expression: Expression, line: number): Type => {
        switch (expression.kind) {
            case "literal":
                return intType;
            case "add": {
                const left = getExpressionType(expression.left, line);
                const right = getExpressionType(expression.right, line);
                if (left.kind !== "int" || right.kind !== "int") {
                    throw new TypeError(line, "'+' needs two ints");
                }

                return intType;
            }
            case "place":
                return getPlaceType(expression.place, line);
            case "borrow":
                return { kind: "reference", access: expression.access, target: getPlaceType(expression.place, line) };
            case "structure": {
                const declaration = structures.get(expression.typeName);
                if (!declaration) {
                    throw new TypeError(line, `unknown structure '${expression.typeName}'`);
                }
                if (declaration.union) {
                    throw new TypeError(line, `R49: a ${declaration.name} value is built with '${declaration.name}.Case(value)'`);
                }
                const given = expression.fields.map((field) => field.name);
                const expected = declaration.fields.map((field) => field.name);
                if (given.length !== expected.length || expected.some((name) => !given.includes(name))) {
                    throw new TypeError(line, `a ${declaration.name} literal needs exactly the fields ${expected.join(", ")}`);
                }
                for (const field of expression.fields) {
                    const fieldType = declaration.fields.find((candidate) => candidate.name === field.name)?.type as Type;
                    const valueType = getExpressionType(field.value, line);
                    if (!isAssignable(fieldType, valueType)) {
                        throw new TypeError(line, `field '${field.name}' needs ${formatType(fieldType)}, found ${formatType(valueType)}`);
                    }
                }

                return { kind: "structure", name: declaration.name };
            }
            case "box": {
                const target = getExpressionType(expression.value, line);
                if (containsFile(target, structures)) {
                    throw new TypeError(line, "R40: a File cannot sit inside a Box");
                }

                return { kind: "box", target };
            }
            case "list": {
                const first = expression.elements[0];
                if (!first) {
                    throw new TypeError(line, "a list literal needs at least one element");
                }
                const element = getExpressionType(first, line);
                for (const other of expression.elements.slice(1)) {
                    if (!isAssignable(element, getExpressionType(other, line))) {
                        throw new TypeError(line, "all elements of a list literal need the same type");
                    }
                }

                return { kind: "list", element };
            }
            case "items": {
                const listType = getPlaceType(expression.place, line);
                if (listType.kind !== "list") {
                    throw new TypeError(line, `items() needs a list, found ${formatType(listType)}`);
                }

                return { kind: "slice", access: expression.access, element: listType.element };
            }
            case "closure": {
                const outerNames = new Set([...names.keys()].filter(isVisible));
                scopes.push(new Set());
                for (const parameter of expression.parameters) {
                    checkTypeExists(parameter.type, line);
                    declareName(parameter.name, { type: parameter.type, mutable: false, line });
                }
                for (const moved of expression.moves) {
                    if (!outerNames.has(moved)) {
                        throw new TypeError(line, `'^${moved}' needs an outer name`);
                    }
                    if (containsFile((names.get(moved) as NameInfo).type, structures)) {
                        throw new TypeError(line, `R40: the closure cannot capture the File '${moved}' with '^'`);
                    }
                }
                const body: Body = { kind: "closure", name: `the closure on line ${line}`, fallible: false, returns: [] };
                bodies.push(body);
                visit(expression.body);
                const result = expression.result ? getExpressionType(expression.result, line) : ({ kind: "unit" } as Type);
                checkReturns(body, result);
                bodies.pop();
                scopes.pop();
                // R53: the same captured places as the checker. A closure that writes only through `counter.*` still writes.
                const captures = findCapturedPlaces(expression, (name) => outerNames.has(name), (name) => {
                    const type = names.get(name)?.type;

                    return (type?.kind === "function" && type.writes) || (type?.kind === "reference" && type.access === "write" && type.target.kind === "function");
                });
                const writes = [...captures.values()].some((mode) => mode === "write");

                return { kind: "function", parameters: expression.parameters.map((parameter) => parameter.type), result, writes, owns: expression.moves.length > 0 };
            }
            case "call": {
                const declared = functions.get(expression.callee);
                if (declared?.fallible && !triedCalls.has(expression)) {
                    throw new TypeError(line, `R47: '${declared.name}' can fail, so its call needs 'try'`);
                }
                if (declared && declared.typeParameters.length > 0) {
                    return getGenericCallType(expression, declared, line);
                }
                const calleeType = declared ? null : getCalledClosureType(expression.callee, line);
                const parameters: Parameter[] = declared ? declared.parameters : (calleeType as Extract<Type, { kind: "function" }>).parameters.map((type, index) => ({ name: `#${index}`, owned: false, type, arrows: [] }));
                const calleeName = declared ? declared.name : expression.callee;
                if (parameters.length !== expression.arguments.length) {
                    throw new TypeError(line, `'${calleeName}' takes ${parameters.length} arguments`);
                }
                for (const [index, argument] of expression.arguments.entries()) {
                    const parameter = parameters[index] as Parameter;
                    if (argument.moved !== parameter.owned) {
                        throw new TypeError(line, `argument ${index + 1} of '${calleeName}' ${parameter.owned ? "needs" : "cannot have"} '^'`);
                    }
                    if (argument.moved && argument.value.kind !== "place") {
                        throw new TypeError(line, "'^' needs a place");
                    }
                    checkArgumentFits(parameter.type, getExpressionType(argument.value, line), index, calleeName, line);
                }

                if (declared) {
                    noteFreshCallSite(expression, declared, declared.resultType);
                }

                return declared ? declared.resultType : (calleeType as Extract<Type, { kind: "function" }>).result;
            }
            case "open":
                return { kind: "file" };
            case "arena":
                return { kind: "arena" };
            case "size": {
                const fileType = getPlaceType(expression.place, line);
                if (fileType.kind !== "file") {
                    throw new TypeError(line, `size() needs a File, found ${formatType(fileType)}`);
                }

                return intType;
            }
            case "replace": {
                const placeType = getPlaceType(expression.place, line);
                const valueType = getExpressionType(expression.value, line);
                if (!isAssignable(placeType, valueType)) {
                    throw new TypeError(line, `replace() cannot put ${formatType(valueType)} into ${formatType(placeType)}`);
                }

                return placeType;
            }
            case "create": {
                const arenaType = getPlaceType(expression.arena, line);
                if (arenaType.kind !== "arena") {
                    throw new TypeError(line, `${expression.access === "read" ? "create" : "createMutable"}() needs an Arena, found ${formatType(arenaType)}`);
                }
                const valueType = getExpressionType(expression.value, line);
                if (ownsMemory(valueType, structures) || containsFile(valueType, structures)) {
                    throw new TypeError(line, `R43: a value in an arena must own nothing, but ${formatType(valueType)} does`);
                }
                arenaSites.set(`#${expression.id}`, valueType);

                return { kind: "reference", access: expression.access, target: valueType };
            }
            case "variant": {
                const declaration = structures.get(expression.typeName);
                if (!declaration?.union) {
                    throw new TypeError(line, `unknown union '${expression.typeName}'`);
                }
                const caseType = declaration.fields.find((field) => field.name === expression.caseName)?.type;
                if (!caseType) {
                    throw new TypeError(line, `${declaration.name} has no case '${expression.caseName}'`);
                }
                const valueType = getExpressionType(expression.value, line);
                if (!isAssignable(caseType, valueType)) {
                    throw new TypeError(line, `R49: the case '${expression.caseName}' of ${declaration.name} needs ${formatType(caseType)}, found ${formatType(valueType)}`);
                }

                return { kind: "structure", name: declaration.name };
            }
            case "try": {
                checkCanFail("try", line);
                if (indexDepth > 0) {
                    throw new TypeError(line, "R47: 'try' cannot stand in an index");
                }
                if (!functions.get(expression.call.callee)?.fallible) {
                    throw new TypeError(line, `R47: 'try' needs a call of a function declared with '!', but '${expression.call.callee}' is not one`);
                }
                triedCalls.add(expression.call);

                return getExpressionType(expression.call, line);
            }
        }
    };

    // An argument must fit its parameter. A closure fits only where its type allows what it owns and writes.
    // R32: a `*` parameter of a function type may only call closures that just read.
    const checkArgumentFits = (parameterType: Type, argumentType: Type, index: number, calleeName: string, line: number): void => {
        if (!isAssignable(parameterType, argumentType)) {
            throw new TypeError(line, `argument ${index + 1} of '${calleeName}' needs ${formatType(parameterType)}, found ${formatType(argumentType)}`);
        }
        if (parameterType.kind === "reference" && parameterType.access === "read" && argumentType.kind === "reference" && argumentType.target.kind === "function" && argumentType.target.writes) {
            throw new TypeError(line, `R32: argument ${index + 1} of '${calleeName}' is a closure that writes its captures, so it needs '&', not '*'`);
        }
    };

    // A generic body can store a value of `T` behind a write reference to a place of a type with `T` in it, such as
    // `slot: &T` or `list: &List<T>`. The place at the call must then take every value of the type that the call gives `T`.
    // A written type such as `&(int) => unit` needs no such check: the body can only store values of that written type.
    const checkGenericStoresFit = (declared: Type, actual: Type, typeArguments: Map<string, Type>, index: number, calleeName: string, line: number): void => {
        const isWrite = (declared.kind === "reference" || declared.kind === "slice") && declared.access === "write";
        if (isWrite && (actual.kind === "reference" || actual.kind === "slice")) {
            const declaredTarget = declared.kind === "reference" ? declared.target : (declared as Extract<Type, { kind: "slice" }>).element;
            const actualTarget = actual.kind === "reference" ? actual.target : actual.element;
            const storedType = substituteType(declaredTarget, typeArguments);
            if (mentionsTypeParameter(declaredTarget) && !isAssignable(actualTarget, storedType)) {
                throw new TypeError(line, `argument ${index + 1} of '${calleeName}' points at ${formatType(actualTarget)}, which cannot take every ${formatType(storedType)} that the call may store there. A closure type must allow what the closure owns and writes`);
            }
        }
        if ((declared.kind === "reference" || declared.kind === "box") && (actual.kind === "reference" || actual.kind === "box")) {
            checkGenericStoresFit(declared.target, actual.target, typeArguments, index, calleeName, line);
        } else if ((declared.kind === "list" || declared.kind === "slice") && (actual.kind === "list" || actual.kind === "slice")) {
            checkGenericStoresFit(declared.element, actual.element, typeArguments, index, calleeName, line);
        }
    };

    // R44: a call whose result has a `new` arrow creates a new place in the arena. It has the type of the result's target.
    const noteFreshCallSite = (expression: Extract<Expression, { kind: "call" }>, declared: FunctionDeclaration, resultType: Type): void => {
        if (resultType.kind === "reference" && declared.resultArrows.some((arrow) => arrow.fresh)) {
            arenaSites.set(`#c${expression.id}`, resultType.target);
        }
    };

    // R35: a call of a generic function infers each type parameter from the arguments, and checks `Copyable`.
    const getGenericCallType = (expression: Extract<Expression, { kind: "call" }>, declared: FunctionDeclaration, line: number): Type => {
        if (declared.parameters.length !== expression.arguments.length) {
            throw new TypeError(line, `'${declared.name}' takes ${declared.parameters.length} arguments`);
        }
        const typeArguments = new Map<string, Type>();
        const unify = (expected: Type, actual: Type): boolean => {
            if (expected.kind === "parameter") {
                const bound = typeArguments.get(expected.name);
                if (bound) {
                    return isSameType(bound, actual);
                }
                typeArguments.set(expected.name, actual);

                return true;
            }
            if (expected.kind !== actual.kind) {
                return false;
            }
            if (expected.kind === "reference" && actual.kind === "reference") {
                return expected.access === actual.access && unify(expected.target, actual.target);
            }
            if (expected.kind === "box" && actual.kind === "box") {
                return unify(expected.target, actual.target);
            }
            if ((expected.kind === "list" && actual.kind === "list") || (expected.kind === "slice" && actual.kind === "slice")) {
                return (expected.kind !== "slice" || actual.kind !== "slice" || expected.access === actual.access) && unify(expected.element, (actual as { element: Type }).element);
            }

            return isSameType(expected, actual);
        };
        const argumentTypes: Type[] = [];
        for (const [index, argument] of expression.arguments.entries()) {
            const parameter = declared.parameters[index] as Parameter;
            if (argument.moved !== parameter.owned) {
                throw new TypeError(line, `argument ${index + 1} of '${declared.name}' ${parameter.owned ? "needs" : "cannot have"} '^'`);
            }
            if (argument.moved && argument.value.kind !== "place") {
                throw new TypeError(line, "'^' needs a place");
            }
            const argumentType = getExpressionType(argument.value, line);
            if (!unify(parameter.type, argumentType)) {
                throw new TypeError(line, `argument ${index + 1} of '${declared.name}' needs ${formatType(parameter.type)}, found ${formatType(argumentType)}`);
            }
            argumentTypes.push(argumentType);
        }
        for (const typeParameter of declared.typeParameters) {
            const bound = typeArguments.get(typeParameter.name);
            if (!bound) {
                throw new TypeError(line, `'${typeParameter.name}' of '${declared.name}' cannot be inferred from the arguments`);
            }
            if (typeParameter.copyable && isMovingType(bound, structures)) {
                throw new TypeError(line, `R35: '${typeParameter.name}' of '${declared.name}' must be Copyable, but ${formatType(bound)} moves`);
            }
            if (containsFile(bound, structures)) {
                throw new TypeError(line, `R40: '${typeParameter.name}' of '${declared.name}' cannot be ${formatType(bound)}, because a File cannot be a type argument`);
            }
        }
        // The same checks as for a call of a plain function, with the types that this call gives the type parameters.
        for (const [index, argumentType] of argumentTypes.entries()) {
            const parameterType = (declared.parameters[index] as Parameter).type;
            checkArgumentFits(substituteType(parameterType, typeArguments), argumentType, index, declared.name, line);
            checkGenericStoresFit(parameterType, argumentType, typeArguments, index, declared.name, line);
        }
        expression.typeArguments = typeArguments;
        const resultType = substituteType(declared.resultType, typeArguments);
        noteFreshCallSite(expression, declared, resultType);

        return resultType;
    };

    // Turns the uses of a generic function's type parameters, which the parser read as structure names, into type parameters.
    const resolveTypeParameters = (declaration: FunctionDeclaration): void => {
        const byName = new Map(declaration.typeParameters.map((parameter) => [parameter.name, parameter]));
        const resolve = (type: Type): Type => {
            if (type.kind === "structure" && byName.has(type.name)) {
                const parameter = byName.get(type.name) as { name: string; copyable: boolean };

                return { kind: "parameter", name: parameter.name, copyable: parameter.copyable };
            }
            switch (type.kind) {
                case "reference":
                case "box":
                    return { ...type, target: resolve(type.target) };
                case "list":
                case "slice":
                    return { ...type, element: resolve(type.element) };
                case "function":
                    return { ...type, parameters: type.parameters.map(resolve), result: resolve(type.result) };
                default:
                    return type;
            }
        };
        for (const parameter of declaration.parameters) {
            parameter.type = resolve(parameter.type);
        }
        declaration.resultType = resolve(declaration.resultType);
    };

    // A called name that is not a function is a closure, or a reference to one.
    const getCalledClosureType = (name: string, line: number): Type => {
        const info = names.get(name);
        if (!info || !isVisible(name)) {
            throw new TypeError(line, `unknown function '${name}'`);
        }
        const type = info.type.kind === "reference" ? info.type.target : info.type;
        if (type.kind !== "function") {
            throw new TypeError(line, `'${name}' is not a function`);
        }

        return type;
    };

    const declareName = (name: string, info: NameInfo): void => {
        if (names.has(name) || functions.has(name)) {
            throw new TypeError(info.line, `'${name}' is declared twice. The prototype needs unique names`);
        }
        names.set(name, info);
        (scopes[scopes.length - 1] as Set<string>).add(name);
    };

    // An arrow path starts at a parameter and follows at least one reference: `point.*.x`.
    // `.*` on a structure, at the end, means: wherever the references inside it point.
    const checkArrowPath = (path: string, parameters: Parameter[], line: number): void => {
        const [root, ...segments] = path.split(".");
        const parameter = parameters.find((candidate) => candidate.name === root);
        if (!parameter) {
            throw new TypeError(line, `arrow '${path}' must start at a parameter`);
        }
        let type = parameter.type;
        let followsReference = false;
        for (const [index, segment] of segments.entries()) {
            if (segment === "*" && (type.kind === "parameter" || type.kind === "function")) {
                // `.*` on a value of a type parameter: wherever its references point. R56: on a closure, wherever its captures point.
                if (index !== segments.length - 1) {
                    throw new TypeError(line, `arrow '${path}' cannot continue after a type parameter or a closure`);
                }
                followsReference = true;
            } else if (segment === "*" && type.kind === "slice") {
                type = type.element;
                followsReference = true;
            } else if (segment === "*" && type.kind === "box") {
                // The value in a box belongs to the box. Following it does not leave the parameter.
                type = type.target;
            } else if (segment === "*") {
                if (type.kind === "reference") {
                    type = type.target;
                } else if (type.kind !== "structure" || index !== segments.length - 1) {
                    throw new TypeError(line, `arrow '${path}' follows a value that is not a reference`);
                }
                followsReference = true;
            } else {
                const fieldType = getFieldType(type, segment, structures);
                if (!fieldType) {
                    throw new TypeError(line, `arrow '${path}' names the unknown field '${segment}'`);
                }
                type = fieldType;
            }
        }
        if (!followsReference) {
            throw new TypeError(line, `R21: arrow '${path}' points into the parameter itself, which ends with the call`);
        }
    };

    // R21: every reference in the result needs an arrow that says where it may point.
    const checkResultArrows = (declaration: FunctionDeclaration): void => {
        for (const arrow of declaration.resultArrows) {
            checkArrowPath(arrow.path, declaration.parameters, declaration.line);
            if (arrow.fresh) {
                checkFreshArrow(declaration, arrow.path, arrow.field);
            }
            if (arrow.field !== null && !getFieldType(declaration.resultType, arrow.field, structures)) {
                throw new TypeError(declaration.line, `the result has no field '${arrow.field}'`);
            }
        }
        for (const relative of listReferencePaths(declaration.resultType, structures)) {
            const isCovered = declaration.resultArrows.some((arrow) => arrow.field === null || relative === arrow.field || relative.startsWith(`${arrow.field}.`));
            if (!isCovered) {
                throw new TypeError(declaration.line, `R21: the result of '${declaration.name}' holds a reference${relative === "" ? "" : ` at '${relative}'`} without an arrow`);
            }
        }
    };

    // R44: `-> new a.*` needs an arena parameter behind a reference, and a result that is one reference.
    const checkFreshArrow = (declaration: FunctionDeclaration, path: string, field: string | null): void => {
        const [root, ...segments] = path.split(".");
        const parameterType = declaration.parameters.find((candidate) => candidate.name === root)?.type;
        const isArenaReference = parameterType?.kind === "reference" && parameterType.target.kind === "arena";
        if (field !== null || segments.length !== 1 || segments[0] !== "*" || !isArenaReference) {
            throw new TypeError(declaration.line, `R44: 'new ${path}' needs the form 'new arena.*', where 'arena' is a *Arena or &Arena parameter`);
        }
        if (declaration.resultType.kind !== "reference") {
            throw new TypeError(declaration.line, `R44: a 'new' arrow needs a result that is one reference, not ${formatType(declaration.resultType)}`);
        }
    };

    // R22: an arrow on a parameter says what the place behind a write reference may point into after the call.
    const checkParameterArrows = (declaration: FunctionDeclaration, parameter: Parameter): void => {
        if (parameter.arrows.length === 0) {
            return;
        }
        const type = parameter.type;
        if (type.kind !== "reference" || type.access !== "write") {
            throw new TypeError(declaration.line, `R22: only a write reference parameter can have arrows, not '${parameter.name}'`);
        }
        for (const arrow of parameter.arrows) {
            if (arrow.fresh) {
                throw new TypeError(declaration.line, `R44: only a result can have a 'new' arrow, not '${parameter.name}'`);
            }
            checkArrowPath(arrow.path, declaration.parameters, declaration.line);
            if (arrow.field !== null && !getFieldType(type.target, arrow.field, structures)) {
                throw new TypeError(declaration.line, `'${parameter.name}' points at a value without the field '${arrow.field}'`);
            }
        }
    };

    const checkFunctions = (): void => {
        for (const declaration of program.functions) {
            if (functions.has(declaration.name)) {
                throw new TypeError(declaration.line, `function '${declaration.name}' is declared twice`);
            }
            functions.set(declaration.name, declaration);
        }
        for (const declaration of program.functions) {
            resolveTypeParameters(declaration);
            checkTypeExists(declaration.resultType, declaration.line);
            scopes.push(new Set());
            for (const parameter of declaration.parameters) {
                checkTypeExists(parameter.type, declaration.line);
                if (!parameter.owned && parameter.type.kind !== "reference" && parameter.type.kind !== "slice" && isMovingType(parameter.type, structures)) {
                    throw new TypeError(declaration.line, `R3: the moving parameter '${parameter.name}' needs '^'`);
                }
                declareName(parameter.name, { type: parameter.type, mutable: false, line: declaration.line });
                checkParameterArrows(declaration, parameter);
            }
            checkResultArrows(declaration);
            const body: Body = { kind: "function", name: declaration.name, fallible: declaration.fallible, returns: [] };
            bodies.push(body);
            visit(declaration.body);
            const resultType = declaration.result ? getExpressionType(declaration.result, declaration.resultLine) : { kind: "unit" as const };
            // R45: a function with a result still ends with its final `return`, also when earlier statements return.
            if (!isSameType(resultType, declaration.resultType)) {
                throw new TypeError(declaration.resultLine || declaration.endLine, `'${declaration.name}' must return ${formatType(declaration.resultType)}`);
            }
            checkReturns(body, declaration.resultType);
            bodies.pop();
            scopes.pop();
        }
    };

    const checkTypeExists = (type: Type, line: number): void => {
        if (type.kind === "parameter") {
            return;
        }
        if (type.kind === "function") {
            type.parameters.forEach((parameter) => checkTypeExists(parameter, line));
            checkTypeExists(type.result, line);
        } else if (type.kind === "list" || type.kind === "slice") {
            checkTypeExists(type.element, line);
        } else if (type.kind === "reference" || type.kind === "box") {
            checkTypeExists(type.target, line);
            if (type.kind === "box" && containsFile(type.target, structures)) {
                throw new TypeError(line, "R40: a File cannot sit inside a Box");
            }
        } else if (type.kind === "structure" && !structures.has(type.name)) {
            throw new TypeError(line, `unknown structure '${type.name}'`);
        }
    };

    // A structure cannot contain itself inline, only behind a reference or a box (R54).
    const checkNotInline = (name: string, type: Type, line: number, visited = new Set<string>()): void => {
        if (type.kind !== "structure") {
            return;
        }
        if (type.name === name) {
            throw new TypeError(line, `'${name}' contains itself`);
        }
        if (visited.has(type.name)) {
            return;
        }
        visited.add(type.name);
        for (const field of (structures.get(type.name) as StructureDeclaration).fields) {
            checkNotInline(name, field.type, line, visited);
        }
    };

    const checkStructures = (): void => {
        for (const declaration of program.structures) {
            if (structures.has(declaration.name)) {
                throw new TypeError(declaration.line, `structure '${declaration.name}' is declared twice`);
            }
            structures.set(declaration.name, declaration);
        }
        for (const declaration of program.structures) {
            for (const field of declaration.fields) {
                checkTypeExists(field.type, declaration.line);
                checkNotInline(declaration.name, field.type, declaration.line);
                if (containsFile(field.type, structures)) {
                    const where = declaration.union ? "a union case" : "a structure field";
                    throw new TypeError(declaration.line, `R40: the ${declaration.union ? "case" : "field"} '${field.name}' of '${declaration.name}' holds a File, which cannot be ${where}`);
                }
                if (!declaration.moving && isMovingType(field.type, structures)) {
                    if (declaration.union) {
                        throw new TypeError(declaration.line, `R49: '${declaration.name}' has the moving case '${field.name}', so it must be a moving union`);
                    }
                    throw new TypeError(declaration.line, `R18: '${declaration.name}' holds the moving field '${field.name}', so it must be a moving structure`);
                }
            }
        }
    };

    const visit = (statements: Statement[]): void => {
        for (const statement of statements) {
            switch (statement.kind) {
                case "declare": {
                    const type = getExpressionType(statement.value, statement.line);
                    if (type.kind === "unit") {
                        throw new TypeError(statement.line, "a unit value cannot be bound");
                    }
                    declareName(statement.name, { type, mutable: statement.mutable, line: statement.line });
                    break;
                }
                case "append": {
                    const listType = getPlaceType(statement.list, statement.line);
                    if (listType.kind !== "list") {
                        throw new TypeError(statement.line, `append() needs a list, found ${formatType(listType)}`);
                    }
                    const valueType = getExpressionType(statement.value, statement.line);
                    if (!isAssignable(listType.element, valueType)) {
                        throw new TypeError(statement.line, `append() needs ${formatType(listType.element)}, found ${formatType(valueType)}`);
                    }
                    break;
                }
                case "for": {
                    const iterableType = getExpressionType(statement.iterable, statement.line);
                    if (statement.drain) {
                        // R41: the checker moves the list into a hidden name, and each iteration moves one element out of it.
                        if (iterableType.kind !== "list") {
                            throw new TypeError(statement.line, `R41: drain() needs a list, found ${formatType(iterableType)}`);
                        }
                        declareName(`__for${statement.id}`, { type: iterableType, mutable: false, line: statement.line });
                        scopes.push(new Set());
                        declareName(statement.binding, { type: iterableType.element, mutable: false, line: statement.line });
                        visit(statement.body);
                        scopes.pop();
                        break;
                    }
                    if (iterableType.kind !== "slice") {
                        throw new TypeError(statement.line, `for needs a slice, found ${formatType(iterableType)}`);
                    }
                    // The checker keeps the slice in a hidden name for the whole loop.
                    declareName(`__for${statement.id}`, { type: iterableType, mutable: false, line: statement.line });
                    scopes.push(new Set());
                    declareName(statement.binding, { type: { kind: "reference", access: iterableType.access, target: iterableType.element }, mutable: false, line: statement.line });
                    visit(statement.body);
                    scopes.pop();
                    break;
                }
                case "expression":
                    if (!["call", "try", "replace", "create", "open", "arena", "size"].includes(statement.value.kind)) {
                        throw new TypeError(statement.line, "only a call can stand alone");
                    }
                    statement.valueType = getExpressionType(statement.value, statement.line);
                    break;
                case "free":
                case "close":
                    checkRelease(statement);
                    break;
                case "defer":
                    checkRelease(statement.statement);
                    break;
                case "assign": {
                    const targetType = getPlaceType(statement.target, statement.line);
                    const valueType = getExpressionType(statement.value, statement.line);
                    if (!isAssignable(targetType, valueType)) {
                        throw new TypeError(statement.line, `cannot assign ${formatType(valueType)} to ${formatType(targetType)}`);
                    }
                    break;
                }
                case "block":
                case "while":
                    visitScope(statement.body);
                    break;
                case "if":
                    visitScope(statement.then);
                    if (statement.otherwise) {
                        visitScope(statement.otherwise);
                    }
                    break;
                case "return": {
                    const body = getBody();
                    if (body.kind === "program") {
                        throw new TypeError(statement.line, "'return' needs a function or closure body");
                    }
                    const type = statement.value ? getExpressionType(statement.value, statement.line) : ({ kind: "unit" } as Type);
                    body.returns.push({ type, line: statement.line });
                    break;
                }
                case "fail":
                    checkCanFail("fail", statement.line);
                    break;
                case "match":
                    checkMatch(statement);
                    break;
            }
        }
    };

    // R50: one arm for each case of the union. Each arm binds a reference to the payload, visible in the arm only.
    const checkMatch = (statement: Extract<Statement, { kind: "match" }>): void => {
        const unionType = getPlaceType(statement.place, statement.line);
        const declaration = unionType.kind === "structure" ? structures.get(unionType.name) : undefined;
        if (!declaration?.union) {
            throw new TypeError(statement.line, `match needs a union, found ${formatType(unionType)}`);
        }
        for (const arm of statement.arms) {
            if (!declaration.fields.some((field) => field.name === arm.caseName)) {
                throw new TypeError(arm.line, `R50: ${declaration.name} has no case '${arm.caseName}'`);
            }
            if (statement.arms.filter((other) => other.caseName === arm.caseName).length > 1) {
                throw new TypeError(arm.line, `R50: the match has two arms for the case '${arm.caseName}'`);
            }
        }
        const missing = declaration.fields.find((field) => !statement.arms.some((arm) => arm.caseName === field.name));
        if (missing) {
            throw new TypeError(statement.line, `R50: the match has no arm for the case '${missing.name}'`);
        }
        for (const arm of statement.arms) {
            const caseType = declaration.fields.find((field) => field.name === arm.caseName)?.type as Type;
            scopes.push(new Set());
            declareName(arm.binding, { type: { kind: "reference", access: statement.access, target: caseType }, mutable: false, line: arm.line });
            visit(arm.body);
            scopes.pop();
        }
    };

    // R39: `free` needs a value without a File, and `close` needs a File.
    const checkRelease = (statement: Extract<Statement, { kind: "free" | "close" }>): void => {
        const type = getPlaceType({ kind: "name", name: statement.name }, statement.line);
        if (statement.kind === "free" && containsFile(type, structures)) {
            throw new TypeError(statement.line, `R39: free() cannot take ${formatType(type)}, which holds a File. Close the file instead`);
        }
        if (statement.kind === "close" && type.kind !== "file") {
            throw new TypeError(statement.line, `R39: close() needs a File, found ${formatType(type)}`);
        }
    };

    const visitScope = (statements: Statement[]): void => {
        scopes.push(new Set());
        visit(statements);
        scopes.pop();
    };

    try {
        checkStructures();
        checkFunctions();
        visit(program.body);
    } catch (error) {
        if (error instanceof TypeError) {
            return { ok: false, line: error.line, message: error.message };
        }
        throw error;
    }

    return { ok: true, names, structures, functions, arenaSites };
}
