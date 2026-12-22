import { intType, type Access, type Arrow, type Expression, type FunctionDeclaration, type Place, type Statement, type Type } from "../ast.ts";
import { isMovingType, type Functions, type NameInfo, type Structures } from "../types.ts";
import { createPathTools, formatPath, getFollowingStep, getPointedType, isPointer, isSinglePlace, leavesValue, parsePath, UnsupportedError, type Path, type PathTools, type PointerType, type TypedPath } from "./paths.ts";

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
    // `mixed`: folded places behind the arguments. The function sees each of them as one place, so it may move a reference
    // from one of the caller's places to another one.
    | { kind: "call"; into: Path; arguments: string[]; results: CallReference[]; stores: CallReference[]; mixed: Path[] }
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
// `names` holds the types of the names and of the temporaries.
export type Graph = { steps: Step[]; entry: number; names: Map<string, NameInfo>; paths: PathTools };
export type TypeInfo = { names: Map<string, NameInfo>; structures: Structures; functions: Functions };

function requireSupportedType(type: Type, structures: Structures, visited = new Set<string>()): void {
    switch (type.kind) {
        case "int":
        case "unit":
            return;
        case "reference":
        case "slice":
            requireSupportedType(getPointedType(type), structures, visited);
            return;
        case "box":
            requireSupportedType(type.target, structures, visited);
            return;
        case "list":
            requireSupportedType(type.element, structures, visited);
            return;
        case "structure":
            if (!visited.has(type.name)) {
                visited.add(type.name);
                structures.get(type.name)?.fields.forEach((field) => requireSupportedType(field.type, structures, visited));
            }
            return;
        default:
            throw new UnsupportedError(`type '${type.kind}'`);
    }
}

// The places that an arrow names, as paths that start at the parameter. In an arrow, `.*` follows a reference or a slice,
// and enters a box. At the end, on a structure, it means everything that the references in it reach, through any number
// of references.
// The paths are folded, because the body knows the places behind a parameter only in folded form. So the caller must
// count every place that the fold stands for.
function expandArrow(arrow: Arrow, declaration: FunctionDeclaration, paths: PathTools): TypedPath[] {
    const [root, ...steps] = parsePath(arrow.path) as [string, ...string[]];
    const parameter = declaration.parameters.find(({ name }) => name === root) as FunctionDeclaration["parameters"][number];
    const fold = (path: Path): Path => paths.foldSteps(parameter.type, path, "place");
    const reached = new Map<string, TypedPath>();
    const visitReached = ({ path, type }: TypedPath): void => {
        for (const inner of paths.listInnerReferences(type)) {
            const holder = inner.type as PointerType;
            const target = { path: fold([...path, ...inner.path, getFollowingStep(holder)]), type: getPointedType(holder) };
            if (!reached.has(formatPath(target.path))) {
                reached.set(formatPath(target.path), target);
                visitReached(target);
            }
        }
    };
    let current: TypedPath = { path: [], type: parameter.type };
    for (const step of steps) {
        const { path, type } = current;
        if (step === "*" && type.kind === "structure") {
            visitReached(current);

            return [...reached.values()].map((target) => ({ path: [root, ...target.path], type: target.type }));
        }
        const actualStep = step !== "*" ? step : isPointer(type) ? getFollowingStep(type) : "box";
        current = { path: fold([...path, actualStep]), type: paths.getTypeAt(type, [actualStep]) };
    }

    return [{ path: [root, ...current.path], type: current.type }];
}

// The arrows for the reference at `relative` inside a value.
const selectArrows = (arrows: Arrow[], relative: Path): Arrow[] => arrows.filter(({ field }) => field === null || relative[0] === field);

// Every reference that the signature speaks about: those in the result, and those behind write reference parameters.
type SignatureReference = { parameter: string | null; relative: Path; type: PointerType; arrows: Arrow[] };

function listSignatureReferences(declaration: FunctionDeclaration, paths: PathTools): SignatureReference[] {
    const list = (parameter: string | null, type: Type, arrows: Arrow[]): SignatureReference[] =>
        paths.listInnerReferences(type).map((inner) => ({ parameter, relative: inner.path, type: inner.type as PointerType, arrows: selectArrows(arrows, inner.path) }));

    return [
        ...list(null, declaration.resultType, declaration.resultArrows),
        ...declaration.parameters.flatMap((parameter) => (parameter.type.kind === "reference" && parameter.arrows.length > 0 ? list(parameter.name, parameter.type.target, parameter.arrows) : [])),
    ];
}

// The folded places behind a parameter that hold references and that the function may write.
function listMixedPlaces(parameter: FunctionDeclaration["parameters"][number], paths: PathTools): Path[] {
    const mixed = new Map<string, Path>();
    const visited = new Set<string>();
    const visit = (path: Path, type: Type, canWrite: boolean): void => {
        if (visited.has(`${canWrite} ${formatPath(path)}`)) {
            return;
        }
        visited.add(`${canWrite} ${formatPath(path)}`);
        for (const inner of paths.listInnerReferences(type)) {
            const holder = inner.type as PointerType;
            const holderPath = paths.foldSteps(parameter.type, [...path, ...inner.path], "place");
            if (canWrite && leavesValue(holderPath) && holderPath.some((step) => step.startsWith("~*"))) {
                mixed.set(formatPath(holderPath), holderPath);
            }
            const target = paths.foldSteps(parameter.type, [...holderPath, getFollowingStep(holder)], "place");
            visit(target, getPointedType(holder), holder.access === "write" && (canWrite || path.length === 0));
        }
    };
    visit([], parameter.type, false);

    return [...mixed.values()];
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
    const names = new Map(types.names);
    const paths = createPathTools(names, types.structures);
    const createTemporary = (type: Type): string => {
        temporaryCount += 1;
        const name = `%${temporaryCount}`;
        names.set(name, { type, mutable: true, line: 0 });

        return name;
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

                return [...holder, paths.getPathType(holder).kind === "box" ? "box" : "*"];
            }
        }
    };
    // The operations that evaluate the indexes in a place.
    const listIndexOperations = (place: Place): Operation[] => {
        if (place.kind === "name") {
            return [];
        }

        return [...listIndexOperations(place.of), ...(place.kind === "index" ? listOperations(place.index, [createTemporary(intType)]) : [])];
    };

    const listCallOperations = (expression: Extract<Expression, { kind: "call" }>, into: Path): Operation[] => {
        const callee = types.functions.get(expression.callee);
        if (!callee) {
            throw new UnsupportedError("a call of a closure");
        }
        requireSupportedFunction(callee, types.structures);
        const temporaries = new Map(callee.parameters.map((parameter) => [parameter.name, createTemporary(parameter.type)]));
        const getTemporary = (parameter: string): string => temporaries.get(parameter) as string;
        // The place that an argument such as `&cursor` was written with.
        const borrowedPlaces = new Map(
            callee.parameters.flatMap((parameter, index) => {
                const value = expression.arguments[index]?.value;

                return value?.kind === "borrow" ? [[parameter.name, toPath(value.place)] as const] : [];
            }),
        );
        const references = listSignatureReferences(callee, paths).map(({ parameter, relative, type, arrows }) => ({
            isResult: parameter === null,
            into: parameter === null ? [...into, ...relative] : [getTemporary(parameter), "*", ...relative],
            names: borrowedPlaces.has(parameter ?? "") ? [[...(borrowedPlaces.get(parameter ?? "") as Path), ...relative]] : [],
            access: type.access,
            sources: arrows
                .flatMap((arrow) => expandArrow(arrow, callee, paths))
                .flatMap((place) => paths.listInnerPlacesOfType(place.type, getPointedType(type)).map((inner) => [...place.path, ...inner]))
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
                mixed: callee.parameters.flatMap((parameter) => listMixedPlaces(parameter, paths).map((path) => [getTemporary(parameter.name), ...path])),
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
                return [expression.left, expression.right].flatMap((operand) => listOperations(operand, [createTemporary(intType)]));
            case "place": {
                const place = toPath(expression.place);
                const type = paths.getPathType(place);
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
                    const from = [createTemporary(paths.getPathType([...into, "_"]))];

                    return [...listOperations(element, from), { kind: "store", place: [...into, "_"], from, isNew: true }];
                });
            case "replace": {
                const place = toPath(expression.place);
                const from = [createTemporary(paths.getPathType(place))];

                return [...listOperations(expression.value, from), ...listIndexOperations(expression.place), { kind: "take", into, place }, { kind: "store", place, from, isNew: false }];
            }
            case "structure":
                return expression.fields.flatMap((field) => listOperations(field.value, [...into, field.name]));
            case "variant":
                return listOperations(expression.value, [...into, expression.caseName]);
            case "call":
                return listCallOperations(expression, into);
            default:
                throw new UnsupportedError(`expression '${expression.kind}'`);
        }
    };

    const getDroppedType = (statement: Extract<Statement, { kind: "expression" }>): Type =>
        statement.value.kind === "call" ? (types.functions.get(statement.value.callee)?.resultType ?? { kind: "unit" }) : (statement.valueType ?? { kind: "unit" });

    const addOperations = (operations: Operation[], line: number, next: number): number => operations.reduceRight((successor, operation) => addStep(operation, line, [successor]), next);

    const listDeclared = (statements: Statement[]): string[] => statements.flatMap((statement) => (statement.kind === "declare" ? [statement.name] : []));

    // `outer`: the names of the blocks around this one. An early `return` ends them too.
    const buildBlock = (statements: Statement[], endLine: number, next: number, outer: string[]): number => {
        const declared = listDeclared(statements);
        const end = addStep({ kind: "end", names: declared }, endLine, [next]);

        return statements.reduceRight((successor, statement) => buildStatement(statement, successor, [...outer, ...declared]), end);
    };

    // A `return` evaluates the value, ends every name, and gives the value to the caller.
    const buildReturn = (value: Expression | null, line: number, scope: string[]): number => {
        const result = createTemporary((declaration as FunctionDeclaration).resultType);
        const promises = listSignatureReferences(declaration as FunctionDeclaration, paths).map(({ parameter, relative, arrows }) => ({
            holder: parameter === null ? [result, ...relative] : [parameter, "*", ...relative],
            allowed: arrows.flatMap((arrow) => expandArrow(arrow, declaration as FunctionDeclaration, paths)).map((place) => place.path),
            isNew: parameter === null,
        }));
        const leave = addStep({ kind: "leave", result, promises }, line, []);

        return addOperations([...(value ? listOperations(value, [result]) : []), { kind: "end", names: scope }], line, leave);
    };

    const buildStatement = (statement: Statement, next: number, scope: string[]): number => {
        switch (statement.kind) {
            case "declare": {
                const { type } = types.names.get(statement.name) as NameInfo;
                requireSupportedType(type, types.structures);
                const from = [createTemporary(type)];

                return addOperations([...listOperations(statement.value, from), { kind: "store", place: [statement.name], from, isNew: true }], statement.line, next);
            }
            case "assign": {
                const place = toPath(statement.target);
                const from = [createTemporary(paths.getPathType(place))];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.target), { kind: "store", place, from, isNew: false }], statement.line, next);
            }
            // The list may move its elements to a larger buffer. So `append` is a store into the place of all elements.
            case "append": {
                const place = [...toPath(statement.list), "_"];
                const from = [createTemporary(paths.getPathType(place))];

                return addOperations([...listOperations(statement.value, from), ...listIndexOperations(statement.list), { kind: "store", place, from, isNew: false }], statement.line, next);
            }
            // The loop keeps the slice or the list in a hidden name. Each iteration borrows an element, or takes one out.
            case "for": {
                const hidden = `__for${statement.id}`;
                const iterableType = paths.getPathType([hidden]);
                requireSupportedType(iterableType, types.structures);
                const from = [createTemporary(iterableType)];
                const element = [createTemporary(paths.getPathType([statement.binding]))];
                const bind: Operation = statement.drain
                    ? { kind: "take", into: element, place: [hidden, "_"] }
                    : { kind: "borrow", into: element, access: (iterableType as PointerType).access, place: [hidden, "[_]"] };
                const end = addStep({ kind: "end", names: [hidden] }, statement.endLine, [next]);
                const head = addStep({ kind: "junction" }, statement.line, []);
                const inside = [...scope, hidden, statement.binding];
                const bodyEnd = addStep({ kind: "end", names: [statement.binding] }, statement.endLine, [head]);
                const body = buildBlock(statement.body, statement.endLine, bodyEnd, inside);
                (steps[head] as Step).successors = [addOperations([bind, { kind: "store", place: [statement.binding], from: element, isNew: true }], statement.line, body), end];

                return addOperations([...listOperations(statement.iterable, from), { kind: "store", place: [hidden], from, isNew: true }], statement.line, head);
            }
            case "expression":
                return addOperations(listOperations(statement.value, [createTemporary(getDroppedType(statement))]), statement.line, next);
            case "block":
                return buildBlock(statement.body, statement.endLine, next, scope);
            case "if": {
                const then = buildBlock(statement.then, statement.thenEndLine, next, scope);
                const otherwise = statement.otherwise ? buildBlock(statement.otherwise, statement.otherwiseEndLine, next, scope) : next;

                return addStep({ kind: "junction" }, statement.line, [then, otherwise]);
            }
            case "while": {
                const head = addStep({ kind: "junction" }, statement.line, []);
                (steps[head] as Step).successors = [buildBlock(statement.body, statement.endLine, head, scope), next];

                return head;
            }
            // Each arm borrows the payload of its case. Every arm is possible.
            case "match": {
                const place = toPath(statement.place);
                const arms = statement.arms.map((arm) => {
                    const bindingType = paths.getPathType([arm.binding]);
                    requireSupportedType(bindingType, types.structures);
                    const from = [createTemporary(bindingType)];
                    const end = addStep({ kind: "end", names: [arm.binding] }, arm.endLine, [next]);
                    const body = buildBlock(arm.body, arm.endLine, end, [...scope, arm.binding]);

                    return addOperations([{ kind: "borrow", into: from, access: statement.access, place: [...place, arm.caseName] }, { kind: "store", place: [arm.binding], from, isNew: true }], arm.line, body);
                });

                return addOperations(listIndexOperations(statement.place), statement.line, addStep({ kind: "junction" }, statement.line, arms));
            }
            case "return":
                return buildReturn(statement.value, statement.line, scope);
            default:
                throw new UnsupportedError(`statement '${statement.kind}'`);
        }
    };

    if (declaration) {
        requireSupportedFunction(declaration, types.structures);
        const scope = [...declaration.parameters.map((parameter) => parameter.name), ...listDeclared(body)];
        const exit = buildReturn(declaration.result, declaration.result ? declaration.resultLine : declaration.endLine, scope);

        return { entry: body.reduceRight((successor, statement) => buildStatement(statement, successor, scope), exit), steps, names, paths };
    }
    const exit = addStep({ kind: "junction" }, 0, []);
    const lastLine = body.reduce((line, statement) => Math.max(line, statement.line), 0);

    return { entry: buildBlock(body, lastLine, exit, []), steps, names, paths };
}
