import { formatType, intType, isSameType, type Expression, type Place, type Program, type Statement, type Type } from "./ast.ts";

export type NameInfo = { type: Type; mutable: boolean; line: number };

export type TypeResult =
    | { ok: true; names: Map<string, NameInfo> }
    | { ok: false; line: number; message: string };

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
        visit(program.body);
    } catch (error) {
        if (error instanceof TypeError) {
            return { ok: false, line: error.line, message: error.message };
        }
        throw error;
    }

    return { ok: true, names };
}
