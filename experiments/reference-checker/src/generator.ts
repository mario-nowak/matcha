import fc from "fast-check";
import { intType, isSameType, substituteType, type Arrow, type Expression, type FunctionDeclaration, type Parameter, type Place, type Program, type Statement, type StructureDeclaration, type Type } from "./ast.ts";
import { parseProgram } from "./parser.ts";
import { findCaptures } from "./types.ts";
import { formatProgram } from "./printer.ts";

type Operation = { kind: number; first: number; second: number; third: number };
type FunctionPlan = { parameterTypes: number[]; resultType: number; arrowMode: number; seed: number; operations: Operation[] };
type Binding = { name: string; type: Type; mutable: boolean };
// `writable`: the place can be assigned or borrowed with `&` (R2).
type TypedPlace = { place: Place; type: Type; writable: boolean };
type ScopeKind = "block" | "then" | "otherwise" | "while" | "for";
// A `for` scope remembers its binding and the slice it iterates.
type Scope = { kind: ScopeKind; bindings: Binding[]; statements: Statement[]; thenStatements: Statement[]; loop?: { binding: string; iterable: Expression } };

// `choices` decide every `?` when the interpreter runs the program.
export type GeneratedProgram = { program: Program; source: string; choices: boolean[] };

const maximumDepth = 3;

const pointType: Type = { kind: "structure", name: "Point" };
const pairType: Type = { kind: "structure", name: "Pair" };
const cursorType: Type = { kind: "structure", name: "Cursor" };
const leverType: Type = { kind: "structure", name: "Lever" };
const holderType: Type = { kind: "structure", name: "Holder" };
const boxOf = (target: Type): Type => ({ kind: "box", target });
const listOf = (element: Type): Type => ({ kind: "list", element });
const sliceOf = (access: "read" | "write", element: Type): Type => ({ kind: "slice", access, element });
const readOf = (target: Type): Type => ({ kind: "reference", access: "read", target });
const writeOf = (target: Type): Type => ({ kind: "reference", access: "write", target });

const structures: StructureDeclaration[] = [
    { name: "Point", moving: false, fields: [{ name: "x", type: intType }, { name: "y", type: intType }], line: 0 },
    { name: "Line", moving: false, fields: [{ name: "from", type: pointType }, { name: "to", type: pointType }], line: 0 },
    { name: "Pair", moving: false, fields: [{ name: "start", type: readOf(pointType) }, { name: "end", type: readOf(pointType) }], line: 0 },
    { name: "Cursor", moving: false, fields: [{ name: "target", type: readOf(intType) }, { name: "count", type: intType }], line: 0 },
    { name: "Lever", moving: true, fields: [{ name: "handle", type: writeOf(intType) }, { name: "spare", type: intType }], line: 0 },
    { name: "Holder", moving: true, fields: [{ name: "inner", type: boxOf(intType) }], line: 0 },
];

const typeArgumentPalette: Type[] = [intType, pointType, readOf(pointType), pairType, boxOf(intType), readOf(intType), boxOf(readOf(intType)), writeOf(intType)];
const readCallType: Type = { kind: "function", parameters: [intType], result: intType, writes: false, owns: false };
const writeCallType: Type = { kind: "function", parameters: [intType], result: { kind: "unit" }, writes: false, owns: false };
const parameterPalette: Type[] = [readOf(readCallType), writeOf(writeCallType), intType, pointType, readOf(intType), writeOf(intType), readOf(pointType), writeOf(pointType), readOf(pairType), writeOf(pairType), pairType, writeOf(cursorType), readOf(cursorType), leverType, boxOf(intType), readOf(boxOf(pointType)), writeOf(boxOf(intType)), holderType, sliceOf("read", pointType), sliceOf("write", intType), writeOf(listOf(intType)), sliceOf("read", readOf(intType))];
const listElementPalette: Type[] = [intType, pointType, readOf(intType), readOf(pointType)];
const resultPalette: Type[] = [{ kind: "unit" }, intType, readOf(intType), readOf(pointType), writeOf(intType), writeOf(pointType), pairType, readOf(pairType), cursorType, boxOf(intType), readOf(intType)];

// Generic functions, written once. Two of them break their arrows on purpose, to test R21 and R22.
const genericSource = [
    "item g0<T: Copyable>(g0a: []T): T -> g0a[_].* = { return g0a[0]; };",
    "item g1<T>(g1a: []T): *T -> g1a[_] = { return *g1a[0]; };",
    "item g2<T>(g2a: *T, g2b: *T): *T -> g2a.*, g2b.* = { if ? { val g2c = 1; } return g2a; };",
    "item g3<T: Copyable>(g3a: *T): T -> g3a.*.* = { return g3a.*; };",
    "item g4<T>(g4a: &List<T> -> g4b.*, ^g4b: T): unit = { append(g4a.*, g4b); };",
    "item g5<T: Copyable>(g5a: &T -> g5b.*.*, g5b: *T): unit = { if ? { g5a.* = g5b.*; } };",
    "item g6<T: Copyable>(g6a: []T, g6b: []T): T -> g6a[_].* = { return g6b[0]; };",
    "item g7<T: Copyable>(g7a: &T, g7b: *T): unit = { g7a.* = g7b.*; };",
].join("\n");
const brokenGenerics = new Set(["g6", "g7"]);

// The type parameter `T` of each template, as the type pass would resolve it.
function resolveGeneric(declaration: FunctionDeclaration): FunctionDeclaration {
    const parameter = declaration.typeParameters[0] as { name: string; copyable: boolean };
    const resolve = (type: Type): Type => {
        if (type.kind === "structure" && type.name === parameter.name) {
            return { kind: "parameter", name: parameter.name, copyable: parameter.copyable };
        }
        switch (type.kind) {
            case "reference":
            case "box":
                return { ...type, target: resolve(type.target) };
            case "list":
            case "slice":
                return { ...type, element: resolve(type.element) };
            default:
                return type;
        }
    };

    return { ...declaration, parameters: declaration.parameters.map((item) => ({ ...item, type: resolve(item.type) })), resultType: resolve(declaration.resultType) };
}

let genericTemplates: FunctionDeclaration[] | null = null;

function listGenericTemplates(): FunctionDeclaration[] {
    genericTemplates ??= parseProgram(genericSource).functions.map(resolveGeneric);

    return genericTemplates;
}

function pick<T>(items: T[], index: number): T | undefined {
    return items.length === 0 ? undefined : items[index % items.length];
}

function findStructure(name: string): StructureDeclaration {
    return structures.find((structure) => structure.name === name) as StructureDeclaration;
}

function isMoving(type: Type): boolean {
    if (type.kind === "function") {
        return type.writes || type.owns;
    }

    return (
        (type.kind === "reference" && type.access === "write") ||
        (type.kind === "slice" && type.access === "write") ||
        type.kind === "box" ||
        type.kind === "list" ||
        (type.kind === "structure" && findStructure(type.name).moving)
    );
}

function listReferencePaths(type: Type, prefix = ""): string[] {
    if (type.kind === "reference") {
        return [prefix];
    }
    if (type.kind === "box") {
        return listReferencePaths(type.target, prefix === "" ? "box" : `${prefix}.box`);
    }
    if (type.kind === "slice") {
        return [prefix];
    }
    if (type.kind === "list") {
        return listReferencePaths(type.element, prefix === "" ? "_" : `${prefix}._`);
    }
    if (type.kind !== "structure") {
        return [];
    }

    return findStructure(type.name).fields.flatMap((field) => listReferencePaths(field.type, prefix === "" ? field.name : `${prefix}.${field.name}`));
}

// `writablePath`: every reference followed so far is a write reference.
function expandPlace(place: Place, type: Type, writable: boolean, writablePath: boolean, places: TypedPlace[]): void {
    places.push({ place, type, writable });
    if (type.kind === "structure") {
        for (const field of findStructure(type.name).fields) {
            expandPlace({ kind: "field", of: place, field: field.name }, field.type, writable, writablePath, places);
        }
    } else if (type.kind === "reference") {
        const isWritableTarget = type.access === "write" && writablePath;
        expandPlace({ kind: "dereference", of: place }, type.target, isWritableTarget, isWritableTarget, places);
    } else if (type.kind === "box") {
        // The value in a box can be written exactly when the box can.
        expandPlace({ kind: "dereference", of: place }, type.target, writable, writablePath, places);
    } else if (type.kind === "slice") {
        const isWritableElement = type.access === "write" && writablePath;
        expandPlace({ kind: "index", of: place, index: { kind: "literal", value: 0 } }, type.element, isWritableElement, isWritableElement, places);
    }
}

function hasDereference(place: Place): boolean {
    return place.kind === "dereference" || place.kind === "index" || (place.kind === "field" && hasDereference(place.of));
}

// The places right behind a parameter, which arrows can name: `point.*`, `pair.start.*`, `holder.*.target.*`.
function listArrowCandidates(parameter: Parameter): string[] {
    // Arrows reach the value in a box with `.*`. Elements of a list have no arrow syntax, so they are skipped.
    const toArrowPath = (base: string, relative: string): string | null => {
        if (relative.split(".").includes("_")) {
            return null;
        }

        return relative === "" ? `${base}.*` : `${base}.${relative.replaceAll("box", "*")}.*`;
    };
    const candidates: string[] = [];
    const type = parameter.type;
    if (type.kind === "reference" || type.kind === "slice") {
        candidates.push(`${parameter.name}.*`);
        for (const relative of listReferencePaths(type.kind === "reference" ? type.target : type.element)) {
            const path = toArrowPath(`${parameter.name}.*`, relative);
            if (path) {
                candidates.push(path);
            }
        }
    } else if (type.kind === "structure" || type.kind === "box") {
        for (const relative of listReferencePaths(type)) {
            const path = toArrowPath(parameter.name, relative);
            if (path) {
                candidates.push(path);
            }
        }
    }

    return candidates;
}

class NameSource {
    private counter = 0;

    createName(): string {
        const name = `v${this.counter}`;
        this.counter += 1;

        return name;
    }
}

function listPlacesOfBindings(bindings: Binding[]): TypedPlace[] {
    const places: TypedPlace[] = [];
    for (const binding of bindings) {
        expandPlace({ kind: "name", name: binding.name }, binding.type, binding.mutable, true, places);
    }

    return places;
}

// Builds a sequence of statements from operations. Main code and function bodies use the same builder.
function buildStatements(operations: Operation[], initialBindings: Binding[], functions: FunctionDeclaration[], nameSource: NameSource, closureDepth = 0): { statements: Statement[]; bindings: Binding[] } {
    const createScope = (kind: ScopeKind, thenStatements: Statement[] = []): Scope => ({ kind, bindings: [], statements: [], thenStatements });
    const scopes: Scope[] = [{ ...createScope("block"), bindings: [...initialBindings] }];

    const getCurrentScope = (): Scope => scopes[scopes.length - 1] as Scope;
    const listPlaces = (): TypedPlace[] => listPlacesOfBindings(scopes.flatMap((scope) => scope.bindings));
    const listWritablePlaces = (): TypedPlace[] => listPlaces().filter((typed) => typed.writable);
    const buildLiteral = (name: string, seed: number, depth: number): Expression | undefined => {
        const fields: { name: string; value: Expression }[] = [];
        for (const [index, field] of findStructure(name).fields.entries()) {
            const value = pick(listValuesOfType(field.type, seed + index, depth + 1), seed + index * 7);
            if (!value) {
                return undefined;
            }
            fields.push({ name: field.name, value });
        }

        return { kind: "structure", typeName: name, fields };
    };
    const listValuesOfType = (type: Type, seed: number, depth = 0): Expression[] => {
        const places = listPlaces();
        const values: Expression[] = places.filter((typed) => isSameType(typed.type, type)).map((typed) => ({ kind: "place", place: typed.place }));
        if (type.kind === "int") {
            values.push({ kind: "literal", value: values.length % 10 });

            return values;
        }
        if (type.kind === "unit") {
            return values;
        }
        if (type.kind === "structure") {
            const literal = depth < 3 ? buildLiteral(type.name, seed, depth) : undefined;
            if (literal) {
                values.push(literal);
            }

            return values;
        }
        if (type.kind === "box") {
            const inner = depth < 3 ? pick(listValuesOfType(type.target, seed + 1, depth + 1), seed) : undefined;
            if (inner) {
                values.push({ kind: "box", value: inner });
            }

            return values;
        }
        if (type.kind === "list") {
            const elementValues = depth < 3 ? listValuesOfType(type.element, seed + 1, depth + 1) : [];
            const first = pick(elementValues, seed);
            const second = pick(elementValues, seed + 3);
            if (first && second) {
                values.push({ kind: "list", elements: seed % 2 === 0 ? [first] : [first, second] });
            }

            return values;
        }
        if (type.kind === "slice") {
            const sources = type.access === "write" ? listWritablePlaces() : places;
            for (const typed of sources) {
                if (typed.type.kind === "list" && isSameType(typed.type.element, type.element)) {
                    values.push({ kind: "items", access: type.access, place: typed.place });
                }
            }

            return values;
        }
        if (type.kind === "function" || type.kind === "parameter") {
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
    const buildCall = (operation: Operation): { call: Expression; type: Type } | undefined => {
        const callee = pick(functions, operation.second);
        if (!callee) {
            return undefined;
        }
        const callArguments: { moved: boolean; value: Expression }[] = [];
        for (const [index, parameter] of callee.parameters.entries()) {
            const candidates = parameter.owned
                ? listPlaces()
                      .filter((typed) => isSameType(typed.type, parameter.type))
                      .map((typed): Expression => ({ kind: "place", place: typed.place }))
                : listValuesOfType(parameter.type, operation.third + index);
            const value = pick(candidates, operation.third + index * 5);
            if (!value) {
                return undefined;
            }
            callArguments.push({ moved: parameter.owned, value });
        }

        return { call: { kind: "call", callee: callee.name, arguments: callArguments }, type: callee.resultType };
    };
    const declare = (mutable: boolean, value: Expression, type: Type): void => {
        const name = nameSource.createName();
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
            case "for": {
                const loop = closed.loop as { binding: string; iterable: Expression };
                parent.statements.push({ kind: "for", binding: loop.binding, iterable: loop.iterable, body: closed.statements, line: 0, endLine: 0, id: 0 });
                break;
            }
        }
    };
    const openScope = (kind: ScopeKind): void => {
        if (scopes.length <= maximumDepth) {
            scopes.push(createScope(kind));
        }
    };

    // A closure takes the operations that follow it as its body, so the loop walks an index.
    let operationIndex = 0;
    while (operationIndex < operations.length) {
        const operation = operations[operationIndex] as Operation;
        operationIndex += 1;
        const mutable = operation.first % 2 === 0;
        switch (operation.kind) {
            case 24: {
                if (closureDepth >= 1) {
                    break;
                }
                const bodyLength = operation.first % 4;
                const bodyOperations = operations.slice(operationIndex, operationIndex + bodyLength);
                operationIndex += bodyLength;
                const outerBindings = scopes.flatMap((scope) => scope.bindings);
                const parameters = operation.second % 2 === 0 ? [{ name: nameSource.createName(), type: intType }] : [];
                const built = buildStatements(bodyOperations, [...outerBindings, ...parameters.map((parameter) => ({ ...parameter, mutable: false }))], functions, nameSource, closureDepth + 1);
                const innerPlaces = listPlacesOfBindings(built.bindings);
                const resultKind = operation.third % 3;
                const resultType: Type = resultKind === 0 ? { kind: "unit" } : resultKind === 1 ? intType : readOf(intType);
                const result = resultKind === 0 ? null : (pick(listResultCandidates(resultType, innerPlaces), operation.third) ?? null);
                const movable = outerBindings.filter((binding) => binding.type.kind === "box" || binding.type.kind === "list");
                const moved = operation.third % 5 === 0 ? pick(movable, operation.second) : undefined;
                const closure: Extract<Expression, { kind: "closure" }> = {
                    kind: "closure",
                    moves: moved ? [moved.name] : [],
                    parameters,
                    body: built.statements,
                    result,
                    line: 0,
                    endLine: 0,
                };
                const outerNames = new Set(outerBindings.map((binding) => binding.name));
                const captures = findCaptures(
                    closure,
                    (name) => outerNames.has(name),
                    (name) => {
                        const type = outerBindings.find((binding) => binding.name === name)?.type;

                        return (type?.kind === "function" && type.writes) || (type?.kind === "reference" && type.access === "write" && type.target.kind === "function");
                    },
                );
                const writes = [...captures.values()].some((mode) => mode === "write");
                declare(true, closure, { kind: "function", parameters: parameters.map((parameter) => parameter.type), result: result ? resultType : { kind: "unit" }, writes, owns: closure.moves.length > 0 });
                break;
            }
            case 27:
            case 28:
            case 26: {
                // A call of a generic function with one of several type arguments.
                const callee = pick(
                    functions.filter((candidate) => candidate.typeParameters.length > 0),
                    operation.second,
                );
                const typeArgument = pick(typeArgumentPalette, operation.first);
                if (!callee || !typeArgument) {
                    break;
                }
                const typeParameter = callee.typeParameters[0] as { name: string; copyable: boolean };
                if (typeParameter.copyable && isMoving(typeArgument)) {
                    break;
                }
                const typeArguments = new Map([[typeParameter.name, typeArgument]]);
                const callArguments: { moved: boolean; value: Expression }[] = [];
                for (const [index, parameter] of callee.parameters.entries()) {
                    const parameterType = substituteType(parameter.type, typeArguments);
                    const candidates = parameter.owned
                        ? listPlaces()
                              .filter((typed) => isSameType(typed.type, parameterType))
                              .map((typed): Expression => ({ kind: "place", place: typed.place }))
                        : listValuesOfType(parameterType, operation.third + index);
                    const value = pick(candidates, operation.third + index * 5);
                    if (!value) {
                        break;
                    }
                    callArguments.push({ moved: parameter.owned, value });
                }
                if (callArguments.length !== callee.parameters.length) {
                    break;
                }
                const call: Expression = { kind: "call", callee: callee.name, arguments: callArguments };
                const resultType = substituteType(callee.resultType, typeArguments);
                if (resultType.kind === "unit") {
                    getCurrentScope().statements.push({ kind: "expression", value: call, line: 0 });
                } else {
                    declare(mutable, call, resultType);
                }
                break;
            }
            case 25: {
                const callable = listPlaces().filter((typed) => typed.place.kind === "name" && (typed.type.kind === "function" || (typed.type.kind === "reference" && typed.type.target.kind === "function")));
                const chosen = pick(callable, operation.second);
                if (!chosen || chosen.place.kind !== "name") {
                    break;
                }
                const closureType = (chosen.type.kind === "reference" ? chosen.type.target : chosen.type) as Extract<Type, { kind: "function" }>;
                const callArguments: { moved: boolean; value: Expression }[] = [];
                for (const [index, parameterType] of closureType.parameters.entries()) {
                    const value = pick(listValuesOfType(parameterType, operation.third + index), operation.third + index);
                    if (!value) {
                        break;
                    }
                    callArguments.push({ moved: false, value });
                }
                if (callArguments.length !== closureType.parameters.length) {
                    break;
                }
                const call: Expression = { kind: "call", callee: chosen.place.name, arguments: callArguments };
                if (closureType.result.kind === "unit") {
                    getCurrentScope().statements.push({ kind: "expression", value: call, line: 0 });
                } else {
                    declare(mutable, call, closureType.result);
                }
                break;
            }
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
                if (scopes.length > 1) {
                    closeScope();
                }
                break;
            case 20: {
                const listType = listOf(pick(listElementPalette, operation.second) as Type);
                const value = pick(listValuesOfType(listType, operation.third), operation.third);
                if (value) {
                    declare(mutable, value, listType);
                }
                break;
            }
            case 21: {
                const list = pick(
                    listWritablePlaces().filter((candidate) => candidate.type.kind === "list"),
                    operation.second,
                );
                const value = list && list.type.kind === "list" ? pick(listValuesOfType(list.type.element, operation.third), operation.third) : undefined;
                if (list && value) {
                    getCurrentScope().statements.push({ kind: "append", list: list.place, value, line: 0 });
                }
                break;
            }
            case 22:
            case 23: {
                const access = operation.first % 2 === 0 ? "read" : "write";
                const lists = (access === "write" ? listWritablePlaces() : listPlaces()).filter((candidate) => candidate.type.kind === "list");
                const slices = listPlaces().filter((candidate) => candidate.type.kind === "slice" && candidate.type.access === access);
                const sourceIndex = operation.second % (lists.length + slices.length || 1);
                const list = lists[sourceIndex];
                const slice = slices[sourceIndex - lists.length];
                const element = list && list.type.kind === "list" ? list.type.element : slice && slice.type.kind === "slice" ? slice.type.element : undefined;
                const iterable: Expression | undefined = list ? { kind: "items", access, place: list.place } : slice ? { kind: "place", place: slice.place } : undefined;
                if (!element || !iterable) {
                    break;
                }
                if (operation.kind === 22) {
                    declare(mutable, iterable, sliceOf(access, element));
                } else if (scopes.length <= maximumDepth) {
                    const binding = nameSource.createName();
                    scopes.push({ ...createScope("for"), bindings: [{ name: binding, type: { kind: "reference", access, target: element }, mutable: false }], loop: { binding, iterable } });
                }
                break;
            }
            case 19: {
                const boxType = boxOf(operation.second % 2 === 0 ? intType : pointType);
                const value = pick(listValuesOfType(boxType, operation.third), operation.third);
                if (value) {
                    declare(mutable, value, boxType);
                }
                break;
            }
            case 5:
            case 16:
            case 17:
            case 18: {
                const built = buildCall(operation);
                if (built && built.type.kind === "unit") {
                    getCurrentScope().statements.push({ kind: "expression", value: built.call, line: 0 });
                } else if (built) {
                    declare(mutable, built.call, built.type);
                }
                break;
            }
            case 6: {
                const ints = listValuesOfType(intType, operation.third);
                const value = pick(ints, operation.second) as Expression;
                declare(mutable, operation.third % 3 === 0 ? { kind: "add", left: value, right: { kind: "literal", value: 1 } } : value, intType);
                break;
            }
            case 7: {
                const typed = pick(listPlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "read", place: typed.place }, readOf(typed.type));
                }
                break;
            }
            case 8: {
                const typed = pick(listWritablePlaces(), operation.second);
                if (typed) {
                    declare(mutable, { kind: "borrow", access: "write", place: typed.place }, writeOf(typed.type));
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
            case 10:
            case 11: {
                const isThroughReference = operation.kind === 11;
                const typed = pick(
                    listWritablePlaces().filter((candidate) => hasDereference(candidate.place) === isThroughReference),
                    operation.second,
                );
                const value = typed ? pick(listValuesOfType(typed.type, operation.third), operation.third) : undefined;
                if (typed && value) {
                    getCurrentScope().statements.push({ kind: "assign", target: typed.place, value, line: 0 });
                }
                break;
            }
            case 12: {
                const structure = pick(structures, operation.second) as StructureDeclaration;
                const literal = buildLiteral(structure.name, operation.third, 0);
                if (literal) {
                    declare(mutable, literal, { kind: "structure", name: structure.name });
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

    return { statements: getCurrentScope().statements, bindings: getCurrentScope().bindings };
}

function listResultCandidates(resultType: Type, places: TypedPlace[]): Expression[] {
    const candidates: Expression[] = places.filter((typed) => isSameType(typed.type, resultType)).map((typed) => ({ kind: "place", place: typed.place }));
    if (resultType.kind === "reference") {
        for (const typed of places) {
            if (isSameType(typed.type, resultType.target) && (resultType.access === "read" || typed.writable)) {
                candidates.push({ kind: "borrow", access: resultType.access, place: typed.place });
            }
        }
    }
    if (resultType.kind === "int") {
        candidates.push({ kind: "literal", value: 1 });
    }

    return candidates;
}

function buildFunction(plan: FunctionPlan, index: number, functions: FunctionDeclaration[], nameSource: NameSource): FunctionDeclaration {
    const parameters: Parameter[] = plan.parameterTypes.map((typeIndex) => {
        const type = parameterPalette[typeIndex % parameterPalette.length] as Type;

        return { name: nameSource.createName(), owned: type.kind !== "reference" && type.kind !== "slice" && isMoving(type), type, arrows: [] };
    });
    const candidates = parameters.flatMap(listArrowCandidates);
    // Mode 0 to 4: all candidates, which every body fits. Mode 5 to 7: a random part, which may not fit.
    const chooseArrowPaths = (seed: number): string[] => (plan.arrowMode < 5 ? candidates : candidates.filter((_, candidateIndex) => Math.floor(seed / 2 ** candidateIndex) % 2 === 1));
    for (const [parameterIndex, parameter] of parameters.entries()) {
        const type = parameter.type;
        if (type.kind !== "reference" || type.access !== "write" || listReferencePaths(type.target).length === 0 || plan.seed % 3 === 0) {
            continue;
        }
        const paths = chooseArrowPaths(plan.seed + parameterIndex);
        // Mode 6 and 7 use field arrows, which replace what the field points at after the call.
        parameter.arrows =
            plan.arrowMode >= 6
                ? listReferencePaths(type.target).flatMap((relative) => paths.slice(0, 1).map((path): Arrow => ({ field: relative.split(".")[0] as string, path })))
                : paths.map((path): Arrow => ({ field: null, path }));
    }
    const bindings: Binding[] = parameters.map((parameter) => ({ name: parameter.name, type: parameter.type, mutable: false }));
    const built = buildStatements(plan.operations, bindings, functions, nameSource);
    let resultType = resultPalette[plan.resultType % resultPalette.length] as Type;
    let result = resultType.kind === "unit" ? null : (pick(listResultCandidates(resultType, listPlacesOfBindings(built.bindings)), plan.seed) ?? null);
    let resultArrows: Arrow[] = listReferencePaths(resultType).length === 0 ? [] : chooseArrowPaths(plan.seed * 3 + 1).map((path): Arrow => ({ field: null, path }));
    if (result === null || (listReferencePaths(resultType).length > 0 && resultArrows.length === 0)) {
        resultType = { kind: "unit" };
        result = null;
        resultArrows = [];
    }

    return { name: `f${index}`, typeParameters: [], parameters, resultType, resultArrows, body: built.statements, result, line: 0, resultLine: 0, endLine: 0 };
}

function buildProgram(plans: FunctionPlan[], operations: Operation[], choices: boolean[]): GeneratedProgram {
    const nameSource = new NameSource();
    // Most programs get every working generic function. Some also get one that breaks its arrows.
    const generics = listGenericTemplates().filter((template) => !brokenGenerics.has(template.name) || (choices.length % 9 === 1 && template.name === (choices.length % 2 === 0 ? "g6" : "g7")));
    const functions: FunctionDeclaration[] = [...generics];
    for (const [index, plan] of plans.entries()) {
        functions.push(buildFunction(plan, index, [...functions], nameSource));
    }
    const built = buildStatements(operations, [], functions, nameSource);
    const source = formatProgram({ structures, functions, body: built.statements });

    // Parsing the printed text gives every statement its real line number.
    try {
        return { program: parseProgram(source), source, choices };
    } catch (error) {
        throw new Error(`${String(error)}\n${source}`);
    }
}

// Without `noBias`, fast-check prefers 0 and 1, which open scopes and leave them empty.
const operationArbitrary = fc.record({
    kind: fc.noBias(fc.nat({ max: 28 })),
    first: fc.noBias(fc.nat({ max: 60 })),
    second: fc.noBias(fc.nat({ max: 60 })),
    third: fc.noBias(fc.nat({ max: 60 })),
});

const functionPlanArbitrary = fc.record({
    parameterTypes: fc.array(fc.noBias(fc.nat({ max: 60 })), { minLength: 1, maxLength: 3 }),
    resultType: fc.noBias(fc.nat({ max: 60 })),
    arrowMode: fc.noBias(fc.nat({ max: 7 })),
    seed: fc.noBias(fc.nat({ max: 1000 })),
    operations: fc.array(operationArbitrary, { maxLength: 10, size: "max" }),
});

export const programArbitrary: fc.Arbitrary<GeneratedProgram> = fc
    .tuple(fc.array(functionPlanArbitrary, { minLength: 1, maxLength: 3 }), fc.array(operationArbitrary, { minLength: 1, maxLength: 30, size: "max" }), fc.array(fc.boolean(), { maxLength: 24 }))
    .map(([plans, operations, choices]) => buildProgram(plans, operations, choices));
