import { formatType, intType, isSameType, type Expression, type Place, type Program, type Statement, type StructureDeclaration, type Type } from "./ast.ts";

export type NameInfo = { type: Type; mutable: boolean; line: number };

export type Structures = Map<string, StructureDeclaration>;

export type TypeResult =
    | { ok: true; names: Map<string, NameInfo>; structures: Structures }
    | { ok: false; line: number; message: string };

// R3, R18: a type moves instead of copying if it is a write reference or a `moving structure`.
export function isMovingType(type: Type, structures: Structures): boolean {
    if (type.kind === "reference") {
        return type.access === "write";
    }
    if (type.kind === "structure") {
        return structures.get(type.name)?.moving ?? false;
    }

    return false;
}

export function getFieldType(type: Type, field: string, structures: Structures): Type | undefined {
    if (type.kind !== "structure") {
        return undefined;
    }

    return structures.get(type.name)?.fields.find((candidate) => candidate.name === field)?.type;
}

class TypeError extends Error {
    constructor(
        readonly line: number,
        message: string,
    ) {
        super(message);
    }
}

export function checkTypes(program: Program): TypeResult {
    const names = new Map<string, NameInfo>();
    const structures: Structures = new Map();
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
        if (place.kind === "field") {
            const fieldType = getFieldType(inner, place.field, structures);
            if (!fieldType) {
                throw new TypeError(line, `${formatType(inner)} has no field '${place.field}'`);
            }

            return fieldType;
        }
        if (inner.kind !== "reference") {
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
        }
    };

    const checkTypeExists = (type: Type, line: number): void => {
        if (type.kind === "reference") {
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
                    if (names.has(statement.name)) {
                        throw new TypeError(statement.line, `'${statement.name}' is declared twice. Slice 1 needs unique names`);
                    }
                    const type = getExpressionType(statement.value, statement.line);
                    names.set(statement.name, { type, mutable: statement.mutable, line: statement.line });
                    (scopes[scopes.length - 1] as Set<string>).add(statement.name);
                    break;
                }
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
        visit(program.body);
    } catch (error) {
        if (error instanceof TypeError) {
            return { ok: false, line: error.line, message: error.message };
        }
        throw error;
    }

    return { ok: true, names, structures };
}
