export type Access = "read" | "write";

export type Type = { kind: "int" } | { kind: "reference"; access: Access; target: Type } | { kind: "structure"; name: string };

export type Place = { kind: "name"; name: string } | { kind: "dereference"; of: Place } | { kind: "field"; of: Place; field: string };

export type Expression =
    | { kind: "literal"; value: number }
    | { kind: "add"; left: Expression; right: Expression }
    | { kind: "place"; place: Place }
    | { kind: "borrow"; access: Access; place: Place }
    | { kind: "structure"; typeName: string; fields: { name: string; value: Expression }[] };

export type Statement =
    | { kind: "declare"; mutable: boolean; name: string; value: Expression; line: number }
    | { kind: "assign"; target: Place; value: Expression; line: number }
    | { kind: "block"; body: Statement[]; line: number; endLine: number }
    // `?` is an unknown condition. Values never matter to the reference rules.
    | { kind: "if"; then: Statement[]; otherwise: Statement[] | null; line: number; thenEndLine: number; otherwiseEndLine: number }
    | { kind: "while"; body: Statement[]; line: number; endLine: number };

// A `moving structure` must not be copied: an assignment moves it.
export type StructureDeclaration = { name: string; moving: boolean; fields: { name: string; type: Type }[]; line: number };

export type Program = { structures: StructureDeclaration[]; body: Statement[] };

export const intType: Type = { kind: "int" };

export function isSameType(left: Type, right: Type): boolean {
    if (left.kind === "int" || right.kind === "int") {
        return left.kind === right.kind;
    }
    if (left.kind === "structure" || right.kind === "structure") {
        return left.kind === "structure" && right.kind === "structure" && left.name === right.name;
    }

    return left.access === right.access && isSameType(left.target, right.target);
}

export function formatType(type: Type): string {
    if (type.kind === "int") {
        return "int";
    }
    if (type.kind === "structure") {
        return type.name;
    }

    return (type.access === "read" ? "*" : "&") + formatType(type.target);
}

export function getRootName(place: Place): string {
    return place.kind === "name" ? place.name : getRootName(place.of);
}
