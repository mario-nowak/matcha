import type { Access, Expression, Place, Statement, Type } from "../ast.ts";
import { getFieldType, isMovingType, isUnion, type NameInfo, type Structures } from "../types.ts";

// A place as the code writes it: a name, then fields and `*` steps. `writer.*.count` is `writer`, `*`, `count`.
export type Path = string[];

// The basic operations of the model. A statement becomes several of them, with a temporary such as `%3` for each value.
export type Operation =
    // `into` gets a new reference to `place`.
    | { kind: "borrow"; into: Path; access: Access; place: Path }
    // `into` gets a copy of the value in `place`.
    | { kind: "copy"; into: Path; place: Path }
    // `into` gets the value in `place`, and `place` is empty afterwards.
    | { kind: "move"; into: Path; place: Path }
    // The value in the temporary `from` goes into `place`. `isNew`: the statement declares the name.
    | { kind: "store"; place: Path; from: Path; isNew: boolean }
    // The names end with their block.
    | { kind: "end"; names: string[] }
    // A branch or a merge.
    | { kind: "junction" };

export type Step = { operation: Operation; line: number; successors: number[] };
export type Graph = { steps: Step[]; entry: number };
export type TypeInfo = { names: Map<string, NameInfo>; structures: Structures };

// The program uses a part of the language that the new checker does not cover yet.
export class UnsupportedError extends Error {}

export function getPathType(path: Path, { names, structures }: TypeInfo): Type {
    const [root, ...steps] = path;
    let type = (names.get(root as string) as NameInfo).type;
    for (const step of steps) {
        const next = type.kind === "reference" && step === "*" ? type.target : getFieldType(type, step, structures);
        if (!next) {
            throw new UnsupportedError(`a '${step}' step on the type '${type.kind}'`);
        }
        type = next;
    }

    return type;
}

function requireSupportedType(type: Type, structures: Structures): void {
    const isSupported = type.kind === "int" || type.kind === "unit" || type.kind === "reference" || (type.kind === "structure" && !isUnion(type, structures));
    if (!isSupported) {
        throw new UnsupportedError(`type '${type.kind}'`);
    }
    if (type.kind === "reference") {
        requireSupportedType(type.target, structures);
    }
}

function toPath(place: Place): Path {
    switch (place.kind) {
        case "name":
            return [place.name];
        case "field":
            return [...toPath(place.of), place.field];
        case "dereference":
            return [...toPath(place.of), "*"];
        case "index":
            throw new UnsupportedError("index");
    }
}

// Turns a program body into a graph of basic operations.
// The graph is built from the end to the start, so each step knows the steps after it.
export function buildOperations(body: Statement[], types: TypeInfo): Graph {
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

                return [{ kind: isMovingType(type, types.structures) ? "move" : "copy", into, place }];
            }
            case "borrow":
                return [{ kind: "borrow", into, access: expression.access, place: toPath(expression.place) }];
            case "structure":
                return expression.fields.flatMap((field) => listOperations(field.value, [...into, field.name]));
            default:
                throw new UnsupportedError(`expression '${expression.kind}'`);
        }
    };

    const addOperations = (operations: Operation[], line: number, next: number): number => operations.reduceRight((successor, operation) => addStep(operation, line, [successor]), next);

    const buildBlock = (statements: Statement[], endLine: number, next: number): number => {
        const names = statements.flatMap((statement) => (statement.kind === "declare" ? [statement.name] : []));
        const end = addStep({ kind: "end", names }, endLine, [next]);

        return statements.reduceRight((successor, statement) => buildStatement(statement, successor), end);
    };

    const buildStatement = (statement: Statement, next: number): number => {
        switch (statement.kind) {
            case "declare": {
                requireSupportedType((types.names.get(statement.name) as NameInfo).type, types.structures);
                const from = [createTemporary()];

                return addOperations([...listOperations(statement.value, from), { kind: "store", place: [statement.name], from, isNew: true }], statement.line, next);
            }
            case "assign": {
                const from = [createTemporary()];

                return addOperations([...listOperations(statement.value, from), { kind: "store", place: toPath(statement.target), from, isNew: false }], statement.line, next);
            }
            case "expression":
                return addOperations(listOperations(statement.value, [createTemporary()]), statement.line, next);
            case "block":
                return buildBlock(statement.body, statement.endLine, next);
            case "if": {
                const then = buildBlock(statement.then, statement.thenEndLine, next);
                const otherwise = statement.otherwise ? buildBlock(statement.otherwise, statement.otherwiseEndLine, next) : next;

                return addStep({ kind: "junction" }, statement.line, [then, otherwise]);
            }
            case "while": {
                const head = addStep({ kind: "junction" }, statement.line, []);
                (steps[head] as Step).successors = [buildBlock(statement.body, statement.endLine, head), next];

                return head;
            }
            default:
                throw new UnsupportedError(`statement '${statement.kind}'`);
        }
    };

    const exit = addStep({ kind: "junction" }, 0, []);
    const lastLine = body.reduce((line, statement) => Math.max(line, statement.line), 0);

    return { entry: buildBlock(body, lastLine, exit), steps };
}
