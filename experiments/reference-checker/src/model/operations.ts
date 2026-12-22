import { isSameType, type Access, type Arrow, type Expression, type FunctionDeclaration, type Place, type Statement, type Type } from "../ast.ts";
import { getFieldType, isMovingType, isUnion, listReferencePaths, type Functions, type NameInfo, type Structures } from "../types.ts";

// A place as the code writes it: a name, then steps. `writer.*.count` is `writer`, `*`, `count`.
// - A field, `box` (the value in a box) and `_` (the elements of a list) stay inside the value.
// - `*` follows a reference, and `[_]` follows a slice to an element. These two steps leave the value.
// - `_` and `[_]` stand for any element, because the checker cannot tell indexes apart.
export type Path = string[];

const isFollowing = (step: string): boolean => step === "*" || step === "[_]";

// The position of each step in the path that follows a reference or a slice.
export const listFollowingSteps = (path: Path): number[] => path.flatMap((step, index) => (isFollowing(step) ? [index] : []));

export const leavesValue = (path: Path): boolean => path.some(isFollowing);

// Whether the path names one place. A path with an element step may name another element each time.
export const isSinglePlace = (path: Path): boolean => !path.some((step) => step === "_" || step === "[_]");

// The basic operations of the model. A statement becomes several of them, with a temporary such as `%3` for each value.
export type Operation =
    // `into` gets a new reference to `place`.
    | { kind: "borrow"; into: Path; access: Access; place: Path }
    // `into` gets a copy of the value in `place`.
    | { kind: "copy"; into: Path; place: Path }
    // `into` gets the value in `place`, and `place` is empty afterwards.
    | { kind: "move"; into: Path; place: Path }
    // `into` gets the value in `place`, which gets a new value next, or belongs to a list that a loop empties.
    | { kind: "take"; into: Path; place: Path }
    // The value in the temporary `from` goes into `place`. `isNew`: the statement declares the name.
    | { kind: "store"; place: Path; from: Path; isNew: boolean }
    // A call gives new references to its result and to places behind its arguments. Each one is a borrow through an
    // argument: for `-> stock.*.count`, the result is a borrow of `%1.*.count`, where `%1` holds the argument.
    | { kind: "call"; into: Path; arguments: string[]; results: CallReference[]; stores: CallReference[] }
    // The function returns to its caller. `result` holds the value, and `promises` say where its references may point.
    | { kind: "leave"; result: string; promises: SignaturePromise[] }
    // The names end with their block.
    | { kind: "end"; names: string[] }
    // A branch or a merge.
    | { kind: "junction" };

// The reference that a call puts into `into`. It borrows one of `sources`, and the signature does not say which one.
// `names`: paths in the calling code that name the place `into` for sure.
export type CallReference = { into: Path; names: Path[]; access: Access; sources: Path[] };
// What a signature allows: the reference in `holder` may point into the places. `isNew`: no old target is allowed.
export type SignaturePromise = { holder: Path; allowed: Path[]; isNew: boolean };

export type Step = { operation: Operation; line: number; successors: number[] };
export type Graph = { steps: Step[]; entry: number };
export type TypeInfo = { names: Map<string, NameInfo>; structures: Structures; functions: Functions };

// The program uses a part of the language that the new checker does not cover yet.
export class UnsupportedError extends Error {}

export type PointerType = Extract<Type, { kind: "reference" | "slice" }>;

function stepInto(type: Type, step: string, structures: Structures): Type {
    if (type.kind === "reference" && step === "*") {
        return type.target;
    }
    if ((type.kind === "slice" && step === "[_]") || (type.kind === "list" && step === "_")) {
        return type.element;
    }
    if (type.kind === "box" && step === "box") {
        return type.target;
    }
    const field = getFieldType(type, step, structures);
    if (!field) {
        throw new UnsupportedError(`a '${step}' step on the type '${type.kind}'`);
    }

    return field;
}

export function getTypeAt(type: Type, steps: Path, structures: Structures): Type {
    return steps.reduce((current: Type, step) => stepInto(current, step, structures), type);
}

export function getPathType([root, ...steps]: Path, { names, structures }: TypeInfo): Type {
    return getTypeAt((names.get(root as string) as NameInfo).type, steps, structures);
}

// What a reference points at, or the element type of a slice.
export const getPointedType = (type: PointerType): Type => (type.kind === "reference" ? type.target : type.element);

export const getFollowingStep = (type: PointerType): string => (type.kind === "reference" ? "*" : "[_]");

function requireSupportedType(type: Type, structures: Structures, outer: string[] = []): void {
    switch (type.kind) {
        case "int":
        case "unit":
            return;
        case "reference":
        case "slice":
            requireSupportedType(getPointedType(type), structures, outer);
            return;
        case "box":
            requireSupportedType(type.target, structures, outer);
            return;
        case "list":
            requireSupportedType(type.element, structures, outer);
            return;
        case "structure":
            if (isUnion(type, structures) || outer.includes(type.name)) {
                throw new UnsupportedError(`the union or recursive type '${type.name}'`);
            }
            structures.get(type.name)?.fields.forEach((field) => requireSupportedType(field.type, structures, [...outer, type.name]));
            return;
        default:
            throw new UnsupportedError(`type '${type.kind}'`);
    }
}

const splitPath = (path: string): Path => (path === "" ? [] : path.split("."));

type TypedPath = { path: Path; type: Type };

// The places that an arrow names, as paths that start at the parameter. In an arrow, `.*` follows a reference or a slice,
// and enters a box. At the end, on a structure, it means everything that the references in it reach, through any number
// of references.
function expandArrow(arrow: Arrow, declaration: FunctionDeclaration, structures: Structures): TypedPath[] {
    const [root, ...steps] = arrow.path.split(".") as [string, ...string[]];
    const parameter = declaration.parameters.find(({ name }) => name === root) as FunctionDeclaration["parameters"][number];
    const listReached = ({ path, type }: TypedPath): TypedPath[] =>
        listReferencePaths(type, structures).flatMap((relative) => {
            const holder = getTypeAt(type, splitPath(relative), structures) as PointerType;
            const reached = { path: [...path, ...splitPath(relative), getFollowingStep(holder)], type: getPointedType(holder) };

            return [reached, ...listReached(reached)];
        });
    let current: TypedPath = { path: [root], type: parameter.type };
    for (const step of steps) {
        const { path, type } = current;
        if (step === "*" && type.kind === "structure") {
            return listReached(current);
        }
        const actualStep = step !== "*" ? step : type.kind === "box" ? "box" : getFollowingStep(type as PointerType);
        current = { path: [...path, actualStep], type: getTypeAt(type, [actualStep], structures) };
    }

    return [current];
}

// The places of the wanted type inside a place, without following a reference.
function listPlacesOfType({ path, type }: TypedPath, wanted: Type, structures: Structures): Path[] {
    const inner =
        type.kind === "structure" ? (structures.get(type.name)?.fields ?? []).map((field) => ({ path: [...path, field.name], type: field.type }))
        : type.kind === "box" ? [{ path: [...path, "box"], type: type.target }]
        : type.kind === "list" ? [{ path: [...path, "_"], type: type.element }]
        : [];

    return [...(isSameType(type, wanted) ? [path] : []), ...inner.flatMap((place) => listPlacesOfType(place, wanted, structures))];
}

// The arrows for the reference at `relative` inside a value.
const selectArrows = (arrows: Arrow[], relative: string): Arrow[] => arrows.filter(({ field }) => field === null || relative === field || relative.startsWith(`${field}.`));

// Every reference that the signature speaks about: those in the result, and those behind write reference parameters.
type SignatureReference = { parameter: string | null; relative: Path; type: PointerType; arrows: Arrow[] };

function listSignatureReferences(declaration: FunctionDeclaration, structures: Structures): SignatureReference[] {
    const list = (parameter: string | null, type: Type, arrows: Arrow[]): SignatureReference[] =>
        listReferencePaths(type, structures).map((relative) => ({
            parameter,
            relative: splitPath(relative),
            type: getTypeAt(type, splitPath(relative), structures) as PointerType,
            arrows: selectArrows(arrows, relative),
        }));

    return [
        ...list(null, declaration.resultType, declaration.resultArrows),
        ...declaration.parameters.flatMap((parameter) => (parameter.type.kind === "reference" && parameter.arrows.length > 0 ? list(parameter.name, parameter.type.target, parameter.arrows) : [])),
    ];
}

function requireSupportedFunction(declaration: FunctionDeclaration, structures: Structures): void {
    if (declaration.typeParameters.length > 0 || declaration.fallible || declaration.resultArrows.some((arrow) => arrow.fresh)) {
        throw new UnsupportedError(`the generic, failing or arena function '${declaration.name}'`);
    }
    [...declaration.parameters.map((parameter) => parameter.type), declaration.resultType].forEach((type) => requireSupportedType(type, structures));
}

// Turns a program body, or the body of `declaration`, into a graph of basic operations.
// The graph is built from the end to the start, so each step knows the steps after it.
export function buildOperations(body: Statement[], declaration: FunctionDeclaration | null, types: TypeInfo): Graph {
    const steps: Step[] = [];
    let temporaryCount = 0;
    const addStep = (operation: Operation, line: number, successors: number[]): number => {
        steps.push({ operation, line, successors });

        return steps.length - 1;
    };
    const createTemporary = (): string => {
        temporaryCount += 1;

        return `%${temporaryCount}`;
    };

    const toPath = (place: Place): Path => {
        switch (place.kind) {
            case "name":
                return [place.name];
            case "field":
                return [...toPath(place.of), place.field];
            case "index":
                return [...toPath(place.of), "[_]"];
            case "dereference": {
                const holder = toPath(place.of);

                return [...holder, getPathType(holder, types).kind === "box" ? "box" : "*"];
            }
        }
    };
    // The operations that evaluate the indexes in a place.
    const listIndexOperations = (place: Place): Operation[] => {
        if (place.kind === "name") {
            return [];
        }

        return [...listIndexOperations(place.of), ...(place.kind === "index" ? listOperations(place.index, [createTemporary()]) : [])];
    };

    const listCallOperations = (expression: Extract<Expression, { kind: "call" }>, into: Path): Operation[] => {
        const callee = types.functions.get(expression.callee);
        if (!callee) {
            throw new UnsupportedError("a call of a closure");
        }
        requireSupportedFunction(callee, types.structures);
        const temporaries = new Map(callee.parameters.map((parameter) => [parameter.name, createTemporary()]));
        const getTemporary = (parameter: string): string => temporaries.get(parameter) as string;
        // The place that an argument such as `&cursor` was written with.
        const borrowedPlaces = new Map(
            callee.parameters.flatMap((parameter, index) => {
                const value = expression.arguments[index]?.value;

                return value?.kind === "borrow" ? [[parameter.name, toPath(value.place)] as const] : [];
            }),
        );
        const references = listSignatureReferences(callee, types.structures).map(({ parameter, relative, type, arrows }) => ({
            isResult: parameter === null,
            into: parameter === null ? [...into, ...relative] : [getTemporary(parameter), "*", ...relative],
            names: borrowedPlaces.has(parameter ?? "") ? [[...(borrowedPlaces.get(parameter ?? "") as Path), ...relative]] : [],
            access: type.access,
            sources: arrows
                .flatMap((arrow) => expandArrow(arrow, callee, types.structures))
                .flatMap((place) => listPlacesOfType(place, getPointedType(type), types.structures))
                .map(([root, ...steps]) => [getTemporary(root as string), ...steps]),
        }));

        return [
            ...expression.arguments.flatMap((argument, index) => listOperations(argument.value, [getTemporary((callee.parameters[index] as FunctionDeclaration["parameters"][number]).name)])),
            {
                kind: "call",
                into,
                arguments: [...temporaries.values()],
                results: references.filter(({ isResult }) => isResult),
                stores: references.filter(({ isResult }) => !isResult),
            },
        ];
    };

    // Lists the operations that put the value of the expression into `into`, in evaluation order.
    // A number needs no operation: it holds no reference, and nothing can conflict with it.
    const listOperations = (expression: Expression, into: Path): Operation[] => {
        switch (expression.kind) {
            case "literal":
                return [];
            case "add":
                return [...listOperations(expression.left, [createTemporary()]), ...listOperations(expression.right, [createTemporary()])];
            case "place": {
                const place = toPath(expression.place);
                const type = getPathType(place, types);
                requireSupportedType(type, types.structures);

                return [...listIndexOperations(expression.place), { kind: isMovingType(type, types.structures) ? "move" : "copy", into, place }];
            }
            case "borrow":
                return [...listIndexOperations(expression.place), { kind: "borrow", into, access: expression.access, place: toPath(expression.place) }];
            // A slice is a reference to the elements of a list.
            case "items":
                return [...listIndexOperations(expression.place), { kind: "borrow", into, access: expression.access, place: [...toPath(expression.place), "_"] }];
            case "box":
                return listOperations(expression.value, [...into, "box"]);
            // Each element goes into the same place `_`, next to the elements before it.
            case "list":
                return expression.elements.flatMap((element) => {
                    const from = [createTemporary()];

                    return [...listOperations(element, from), { kind: "store", place: [...into, "_"], from, isNew: true }];
                });
            case "replace": {
                const from = [createTemporary()];
                const place = toPath(expression.place);

                return [...listOperations(expression.value, from), ...listIndexOperations(expression.place), { kind: "take", into, place }, { kind: "store", place, from, isNew: false }];
            }
            case "structure":
                return expression.fields.flatMap((field) => listOperations(field.value, [...into, field.name]));
            case "call":
                return listCallOperations(expression, into);
            default:
                throw new UnsupportedError(`expression '${expression.kind}'`);
        }
    };

    const addOperations = (operations: Operation[], line: number, next: number): number => operations.reduceRight((successor, operation) => addStep(operation, line, [successor]), next);

    const listDeclared = (statements: Statement[]): string[] => statements.flatMap((statement) => (statement.kind === "declare" ? [statement.name] : []));

    // `outer`: the names of the blocks around this one. An early `return` ends them too.
    const buildBlock = (statements: Statement[], endLine: number, next: number, outer: string[]): number => {
        const names = listDeclared(statements);
        const end = addStep({ kind: "end", names }, endLine, [next]);

        return statements.reduceRight((successor, statement) => buildStatement(statement, successor, [...outer, ...names]), end);
    };

    // A `return` evaluates the value, ends every name, and gives the value to the caller.
    const buildReturn = (value: Expression | null, line: number, names: string[]): number => {
        const result = createTemporary();
        const promises = listSignatureReferences(declaration as FunctionDeclaration, types.structures).map(({ parameter, relative, arrows }) => ({
            holder: parameter === null ? [result, ...relative] : [parameter, "*", ...relative],
            allowed: arrows.flatMap((arrow) => expandArrow(arrow, declaration as FunctionDeclaration, types.structures)).map((place) => place.path),
            isNew: parameter === null,
        }));
        const leave = addStep({ kind: "leave", result, promises }, line, []);

        return addOperations([...(value ? listOperations(value, [result]) : []), { kind: "end", names }], line, leave);
    };

    const buildStatement = (statement: Statement, next: number, names: string[]): number => {
        switch (statement.kind) {
            case "declare": {
                requireSupportedType((types.names.get(statement.name) as NameInfo).type, types.structures);
                const from = [createTemporary()];

                return addOperations([...listOperations(statement.value, from), { kind: "store", place: [statement.name], from, isNew: true }], statement.line, next);
            }
            case "assign": {
                const from = [createTemporary()];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.target), { kind: "store", place: toPath(statement.target), from, isNew: false }], statement.line, next);
            }
            // The list may move its elements to a larger buffer. So `append` is a store into the place of all elements.
            case "append": {
                const from = [createTemporary()];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.list), { kind: "store", place: [...toPath(statement.list), "_"], from, isNew: false }], statement.line, next);
            }
            // The loop keeps the slice or the list in a hidden name. Each iteration borrows an element, or takes one out.
            case "for": {
                const hidden = `__for${statement.id}`;
                requireSupportedType(getPathType([hidden], types), types.structures);
                const from = [createTemporary()];
                const element = [createTemporary()];
                const sliceType = getPathType([hidden], types);
                const bind: Operation = statement.drain
                    ? { kind: "take", into: element, place: [hidden, "_"] }
                    : { kind: "borrow", into: element, access: (sliceType as Extract<Type, { kind: "slice" }>).access, place: [hidden, "[_]"] };
                const end = addStep({ kind: "end", names: [hidden] }, statement.endLine, [next]);
                const head = addStep({ kind: "junction" }, statement.line, []);
                const inside = [...names, hidden, statement.binding];
                const bodyEnd = addStep({ kind: "end", names: [statement.binding] }, statement.endLine, [head]);
                const body = buildBlock(statement.body, statement.endLine, bodyEnd, inside);
                (steps[head] as Step).successors = [addOperations([bind, { kind: "store", place: [statement.binding], from: element, isNew: true }], statement.line, body), end];

                return addOperations([...listOperations(statement.iterable, from), { kind: "store", place: [hidden], from, isNew: true }], statement.line, head);
            }
            case "expression":
                return addOperations(listOperations(statement.value, [createTemporary()]), statement.line, next);
            case "block":
                return buildBlock(statement.body, statement.endLine, next, names);
            case "if": {
                const then = buildBlock(statement.then, statement.thenEndLine, next, names);
                const otherwise = statement.otherwise ? buildBlock(statement.otherwise, statement.otherwiseEndLine, next, names) : next;

                return addStep({ kind: "junction" }, statement.line, [then, otherwise]);
            }
            case "while": {
                const head = addStep({ kind: "junction" }, statement.line, []);
                (steps[head] as Step).successors = [buildBlock(statement.body, statement.endLine, head, names), next];

                return head;
            }
            case "return":
                return buildReturn(statement.value, statement.line, names);
            default:
                throw new UnsupportedError(`statement '${statement.kind}'`);
        }
    };

    if (declaration) {
        requireSupportedFunction(declaration, types.structures);
        const names = [...declaration.parameters.map((parameter) => parameter.name), ...listDeclared(body)];
        const exit = buildReturn(declaration.result, declaration.result ? declaration.resultLine : declaration.endLine, names);

        return { entry: body.reduceRight((successor, statement) => buildStatement(statement, successor, names), exit), steps };
    }
    const exit = addStep({ kind: "junction" }, 0, []);
    const lastLine = body.reduce((line, statement) => Math.max(line, statement.line), 0);

    return { entry: buildBlock(body, lastLine, exit, []), steps };
}
