export type Access = "read" | "write";

// `Box<T>` owns one value on the heap. `b.*` is that value. A box moves, and its value is freed with it.
export type Type = { kind: "int" } | { kind: "unit" } | { kind: "reference"; access: Access; target: Type } | { kind: "structure"; name: string } | { kind: "box"; target: Type };

export type Place = { kind: "name"; name: string } | { kind: "dereference"; of: Place } | { kind: "field"; of: Place; field: string };

export type Expression =
    | { kind: "literal"; value: number }
    | { kind: "add"; left: Expression; right: Expression }
    | { kind: "place"; place: Place }
    | { kind: "borrow"; access: Access; place: Place }
    | { kind: "structure"; typeName: string; fields: { name: string; value: Expression }[] }
    | { kind: "call"; callee: string; arguments: Argument[] }
    | { kind: "box"; value: Expression };

// `^place` passes a value to a `^` parameter. For a moving value it is a move.
export type Argument = { moved: boolean; value: Expression };

export type Statement =
    | { kind: "declare"; mutable: boolean; name: string; value: Expression; line: number }
    | { kind: "assign"; target: Place; value: Expression; line: number }
    | { kind: "block"; body: Statement[]; line: number; endLine: number }
    // `?` is an unknown condition. Values never matter to the reference rules.
    | { kind: "if"; then: Statement[]; otherwise: Statement[] | null; line: number; thenEndLine: number; otherwiseEndLine: number }
    | { kind: "while"; body: Statement[]; line: number; endLine: number }
    | { kind: "expression"; value: Expression; line: number };

// An arrow says where a reference may point after the function: `-> point.*.x`. `field` limits it to one field.
export type Arrow = { field: string | null; path: string };

export type Parameter = { name: string; owned: boolean; type: Type; arrows: Arrow[] };

export type FunctionDeclaration = {
    name: string;
    parameters: Parameter[];
    resultType: Type;
    resultArrows: Arrow[];
    body: Statement[];
    // The final `return`, if the function returns a value.
    result: Expression | null;
    line: number;
    resultLine: number;
    endLine: number;
};

// A `moving structure` must not be copied: an assignment moves it.
export type StructureDeclaration = { name: string; moving: boolean; fields: { name: string; type: Type }[]; line: number };

export type Program = { structures: StructureDeclaration[]; functions: FunctionDeclaration[]; body: Statement[] };

export const intType: Type = { kind: "int" };

export function isSameType(left: Type, right: Type): boolean {
    if (left.kind === "int" || right.kind === "int" || left.kind === "unit" || right.kind === "unit") {
        return left.kind === right.kind;
    }
    if (left.kind === "structure" || right.kind === "structure") {
        return left.kind === "structure" && right.kind === "structure" && left.name === right.name;
    }
    if (left.kind === "box" || right.kind === "box") {
        return left.kind === "box" && right.kind === "box" && isSameType(left.target, right.target);
    }

    return left.access === right.access && isSameType(left.target, right.target);
}

export function formatType(type: Type): string {
    if (type.kind === "int" || type.kind === "unit") {
        return type.kind;
    }
    if (type.kind === "structure") {
        return type.name;
    }
    if (type.kind === "box") {
        return `Box<${formatType(type.target)}>`;
    }

    return (type.access === "read" ? "*" : "&") + formatType(type.target);
}

export function getRootName(place: Place): string {
    return place.kind === "name" ? place.name : getRootName(place.of);
}
