import fc from "fast-check";
import { intType, isSameType, type Expression, type Place, type Program, type Statement, type Type } from "./ast.ts";
import { parseProgram } from "./parser.ts";
import { formatProgram } from "./printer.ts";

type Operation = { kind: number; first: number; second: number; third: number };
type Binding = { name: string; type: Type; mutable: boolean };
type TypedPlace = { place: Place; type: Type };
type ScopeKind = "block" | "then" | "otherwise" | "while";
type Scope = { kind: ScopeKind; bindings: Binding[]; statements: Statement[]; thenStatements: Statement[] };

// `choices` decide every `?` when the interpreter runs the program.
export type GeneratedProgram = { program: Program; source: string; choices: boolean[] };

const maximumDepth = 3;

function pick<T>(items: T[], index: number): T | undefined {
    return items.length === 0 ? undefined : items[index % items.length];
}

function listPlacesOfBinding(binding: Binding): TypedPlace[] {
    const places: TypedPlace[] = [];
    let place: Place = { kind: "name", name: binding.name };
    let type = binding.type;
    places.push({ place, type });
    while (type.kind === "reference") {
        place = { kind: "dereference", of: place };
        type = type.target;
        places.push({ place, type });
    }

    return places;
}

function buildProgram(operations: Operation[], choices: boolean[]): GeneratedProgram {
    const createScope = (kind: ScopeKind, thenStatements: Statement[] = []): Scope => ({ kind, bindings: [], statements: [], thenStatements });
    const scopes: Scope[] = [createScope("block")];
    let nameCounter = 0;

    const getCurrentScope = (): Scope => scopes[scopes.length - 1] as Scope;
    const listVisibleBindings = (): Binding[] => scopes.flatMap((scope) => scope.bindings);
    const listPlaces = (): TypedPlace[] => listVisibleBindings().flatMap(listPlacesOfBinding);
    const isWritable = (typed: TypedPlace, all: TypedPlace[]): boolean => {
        if (typed.place.kind === "name") {
            const name = typed.place.name;

            return listVisibleBindings().some((binding) => binding.name === name && binding.mutable);
        }
        const innerPlace = typed.place.of;
        const inner = all.find((candidate) => candidate.place === innerPlace);

        return inner !== undefined && inner.type.kind === "reference" && inner.type.access === "write";
    };
    const listWritablePlaces = (): TypedPlace[] => {
        const all = listPlaces();

        return all.filter((typed) => isWritable(typed, all));
    };
    const listValuesOfType = (type: Type): Expression[] => {
        const places = listPlaces();
        const values: Expression[] = places.filter((typed) => isSameType(typed.type, type)).map((typed) => ({ kind: "place", place: typed.place }));
        if (type.kind === "int") {
            values.push({ kind: "literal", value: values.length % 10 });

            return values;
        }
        const target = type.target;
        const sources = type.access === "write" ? listWritablePlaces() : places;
        for (const typed of sources) {
            if (isSameType(typed.type, target)) {
                values.push({ kind: "borrow", access: type.access, place: typed.place });
            }
        }

        return values;
    };
    const declare = (mutable: boolean, value: Expression, type: Type): void => {
        const name = `v${nameCounter}`;
        nameCounter += 1;
        getCurrentScope().statements.push({ kind: "declare", mutable, name, value, line: 0 });
        getCurrentScope().bindings.push({ name, type, mutable });
    };
    const closeScope = (): void => {
        const closed = scopes.pop() as Scope;
        const parent = getCurrentScope();
        switch (closed.kind) {
            case "block":
                parent.statements.push({ kind: "block", body: closed.statements, line: 0, endLine: 0 });
                break;
            case "then":
                parent.statements.push({ kind: "if", then: closed.statements, otherwise: null, line: 0, thenEndLine: 0, otherwiseEndLine: 0 });
                break;
            case "otherwise":
                parent.statements.push({ kind: "if", then: closed.thenStatements, otherwise: closed.statements, line: 0, thenEndLine: 0, otherwiseEndLine: 0 });
                break;
            case "while":
                parent.statements.push({ kind: "while", body: closed.statements, line: 0, endLine: 0 });
                break;
        }
    };
    const openScope = (kind: ScopeKind): void => {
        if (scopes.length <= maximumDepth) {
            scopes.push(createScope(kind));
        }
    };

    for (const operation of operations) {
        const mutable = operation.first % 2 === 0;
        switch (operation.kind) {
            case 0:
                openScope("block");
                break;
            case 1:
                openScope("then");
                break;
            case 2:
                openScope("while");
                break;
            case 3:
                if (getCurrentScope().kind === "then") {
                    const then = scopes.pop() as Scope;
                    scopes.push(createScope("otherwise", then.statements));
                }
                break;
            case 4:
            case 5:
                if (scopes.length > 1) {
                    closeScope();
                }
                break;
            case 6: {
                const ints = listValuesOfType(intType);
                const value = pick(ints, operation.second) as Expression;
                declare(mutable, operation.third % 3 === 0 ? { kind: "add", left: value, right: { kind: "literal", value: 1 } } : value, intType);
                break;
            }
            case 7: {
                const typed = pick(listPlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "read", place: typed.place }, { kind: "reference", access: "read", target: typed.type });
                }
                break;
            }
            case 8: {
                const typed = pick(listWritablePlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "write", place: typed.place }, { kind: "reference", access: "write", target: typed.type });
                }
                break;
            }
            case 9: {
                const typed = pick(listPlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "place", place: typed.place }, typed.type);
                }
                break;
            }
            case 10: {
                const binding = pick(
                    listVisibleBindings().filter((candidate) => candidate.mutable),
                    operation.second,
                );
                const value = binding ? pick(listValuesOfType(binding.type), operation.third) : undefined;
                if (binding && value) {
                    getCurrentScope().statements.push({ kind: "assign", target: { kind: "name", name: binding.name }, value, line: 0 });
                }
                break;
            }
            case 11: {
                const typed = pick(
                    listWritablePlaces().filter((candidate) => candidate.place.kind === "dereference"),
                    operation.second,
                );
                const value = typed ? pick(listValuesOfType(typed.type), operation.third) : undefined;
                if (typed && value) {
                    getCurrentScope().statements.push({ kind: "assign", target: typed.place, value, line: 0 });
                }
                break;
            }
            default: {
                const typed = pick(
                    listPlaces().filter((candidate) => candidate.type.kind === "int"),
                    operation.second,
                );
                if (typed) {
                    declare(true, { kind: "place", place: typed.place }, intType);
                }
                break;
            }
        }
    }
    while (scopes.length > 1) {
        closeScope();
    }
    const source = formatProgram({ body: getCurrentScope().statements });

    // Parsing the printed text gives every statement its real line number.
    return { program: parseProgram(source), source, choices };
}

export const programArbitrary: fc.Arbitrary<GeneratedProgram> = fc
    .tuple(
        fc.array(
            // Without `noBias`, fast-check prefers 0 and 1, which open scopes and leave them empty.
            fc.record({
                kind: fc.noBias(fc.nat({ max: 15 })),
                first: fc.noBias(fc.nat({ max: 60 })),
                second: fc.noBias(fc.nat({ max: 60 })),
                third: fc.noBias(fc.nat({ max: 60 })),
            }),
            { minLength: 1, maxLength: 30, size: "max" },
        ),
        fc.array(fc.boolean(), { maxLength: 24 }),
    )
    .map(([operations, choices]) => buildProgram(operations, choices));
