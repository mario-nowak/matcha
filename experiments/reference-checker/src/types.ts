import { formatType, intType, isSameType, substituteType, type Expression, type FunctionDeclaration, type Parameter, type Place, type Program, type Statement, type StructureDeclaration, type Type } from "./ast.ts";

export type NameInfo = { type: Type; mutable: boolean; line: number };

export type Structures = Map<string, StructureDeclaration>;
export type Functions = Map<string, FunctionDeclaration>;

export type TypeResult =
    | { ok: true; names: Map<string, NameInfo>; structures: Structures; functions: Functions }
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

    return type.kind === "box" || type.kind === "list" || (type.kind === "slice" && type.access === "write");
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
                    visitExpression(statement.value);
                    visitPlace(statement.target, "write");
                    break;
                case "append":
                    visitExpression(statement.value);
                    visitPlace(statement.list, "write");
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

// The paths inside a value of this type that hold references, relative to the value. "" is the value itself.
export function listReferencePaths(type: Type, structures: Structures, prefix = ""): string[] {
    // A value of a type parameter may be a reference, so it counts as one.
    if (type.kind === "reference" || type.kind === "parameter") {
        return [prefix];
    }
    if (type.kind === "box") {
        return listReferencePaths(type.target, structures, prefix === "" ? "box" : `${prefix}.box`);
    }
    if (type.kind === "slice") {
        return [prefix];
    }
    if (type.kind === "list") {
        // Every element of a list is the one place `_` (R28).
        return listReferencePaths(type.element, structures, prefix === "" ? "_" : `${prefix}._`);
    }
    if (type.kind !== "structure") {
        return [];
    }

    return (structures.get(type.name) as StructureDeclaration).fields.flatMap((field) => listReferencePaths(field.type, structures, prefix === "" ? field.name : `${prefix}.${field.name}`));
}

export function getFieldType(type: Type, field: string, structures: Structures): Type | undefined {
    if (type.kind !== "structure") {
        return undefined;
    }

    return structures.get(type.name)?.fields.find((candidate) => candidate.name === field)?.type;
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
    const scopes: Set<string>[] = [new Set()];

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
            if (getExpressionType(place.index, line).kind !== "int") {
                throw new TypeError(line, "an index must be an int");
            }

            return inner.element;
        }
        if (place.kind === "field") {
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
                const given = expression.fields.map((field) => field.name);
                const expected = declaration.fields.map((field) => field.name);
                if (given.length !== expected.length || expected.some((name) => !given.includes(name))) {
                    throw new TypeError(line, `a ${declaration.name} literal needs exactly the fields ${expected.join(", ")}`);
                }
                for (const field of expression.fields) {
                    const fieldType = declaration.fields.find((candidate) => candidate.name === field.name)?.type as Type;
                    const valueType = getExpressionType(field.value, line);
                    if (!isSameType(fieldType, valueType)) {
                        throw new TypeError(line, `field '${field.name}' needs ${formatType(fieldType)}, found ${formatType(valueType)}`);
                    }
                }

                return { kind: "structure", name: declaration.name };
            }
            case "box":
                return { kind: "box", target: getExpressionType(expression.value, line) };
            case "list": {
                const first = expression.elements[0];
                if (!first) {
                    throw new TypeError(line, "a list literal needs at least one element");
                }
                const element = getExpressionType(first, line);
                for (const other of expression.elements.slice(1)) {
                    if (!isSameType(getExpressionType(other, line), element)) {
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
                }
                visit(expression.body);
                const result = expression.result ? getExpressionType(expression.result, line) : ({ kind: "unit" } as Type);
                scopes.pop();
                const captures = findCaptures(expression, (name) => outerNames.has(name), (name) => {
                    const type = names.get(name)?.type;

                    return type?.kind === "function" && type.writes;
                });
                const writes = [...captures.values()].some((mode) => mode === "write");

                return { kind: "function", parameters: expression.parameters.map((parameter) => parameter.type), result, writes, owns: expression.moves.length > 0 };
            }
            case "call": {
                const declared = functions.get(expression.callee);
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
                    const argumentType = getExpressionType(argument.value, line);
                    if (!isSameType(argumentType, parameter.type)) {
                        throw new TypeError(line, `argument ${index + 1} of '${calleeName}' needs ${formatType(parameter.type)}, found ${formatType(argumentType)}`);
                    }
                    // R32: a `*` parameter of a function type may only call closures that just read.
                    if (parameter.type.kind === "reference" && parameter.type.access === "read" && argumentType.kind === "reference" && argumentType.target.kind === "function" && argumentType.target.writes) {
                        throw new TypeError(line, `R32: argument ${index + 1} of '${calleeName}' is a closure that writes its captures, so it needs '&', not '*'`);
                    }
                }

                return declared ? declared.resultType : (calleeType as Extract<Type, { kind: "function" }>).result;
            }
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
        for (const [index, argument] of expression.arguments.entries()) {
            const parameter = declared.parameters[index] as Parameter;
            if (argument.moved !== parameter.owned) {
                throw new TypeError(line, `argument ${index + 1} of '${declared.name}' ${parameter.owned ? "needs" : "cannot have"} '^'`);
            }
            const argumentType = getExpressionType(argument.value, line);
            if (!unify(parameter.type, argumentType)) {
                throw new TypeError(line, `argument ${index + 1} of '${declared.name}' needs ${formatType(parameter.type)}, found ${formatType(argumentType)}`);
            }
        }
        for (const typeParameter of declared.typeParameters) {
            const bound = typeArguments.get(typeParameter.name);
            if (!bound) {
                throw new TypeError(line, `'${typeParameter.name}' of '${declared.name}' cannot be inferred from the arguments`);
            }
            if (typeParameter.copyable && isMovingType(bound, structures)) {
                throw new TypeError(line, `R35: '${typeParameter.name}' of '${declared.name}' must be Copyable, but ${formatType(bound)} moves`);
            }
        }
        expression.typeArguments = typeArguments;

        return substituteType(declared.resultType, typeArguments);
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
            if (segment === "*" && type.kind === "parameter") {
                // `.*` on a value of a type parameter: wherever its references point.
                if (index !== segments.length - 1) {
                    throw new TypeError(line, `arrow '${path}' cannot continue after a type parameter`);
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
            visit(declaration.body);
            const resultType = declaration.result ? getExpressionType(declaration.result, declaration.resultLine) : { kind: "unit" as const };
            if (!isSameType(resultType, declaration.resultType)) {
                throw new TypeError(declaration.resultLine || declaration.endLine, `'${declaration.name}' must return ${formatType(declaration.resultType)}`);
            }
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
        } else if (type.kind === "structure" && !structures.has(type.name)) {
            throw new TypeError(line, `unknown structure '${type.name}'`);
        }
    };

    // A structure cannot contain itself inline, only behind a reference.
    const checkNotInline = (name: string, type: Type, line: number): void => {
        if (type.kind !== "structure") {
            return;
        }
        if (type.name === name) {
            throw new TypeError(line, `'${name}' contains itself`);
        }
        for (const field of (structures.get(type.name) as StructureDeclaration).fields) {
            checkNotInline(name, field.type, line);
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
                if (!declaration.moving && isMovingType(field.type, structures)) {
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
                    if (!isSameType(valueType, listType.element)) {
                        throw new TypeError(statement.line, `append() needs ${formatType(listType.element)}, found ${formatType(valueType)}`);
                    }
                    break;
                }
                case "for": {
                    const iterableType = getExpressionType(statement.iterable, statement.line);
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
                    if (statement.value.kind !== "call") {
                        throw new TypeError(statement.line, "only a call can stand alone");
                    }
                    getExpressionType(statement.value, statement.line);
                    break;
                case "assign": {
                    const targetType = getPlaceType(statement.target, statement.line);
                    const valueType = getExpressionType(statement.value, statement.line);
                    if (!isSameType(targetType, valueType)) {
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
            }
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

    return { ok: true, names, structures, functions };
}
