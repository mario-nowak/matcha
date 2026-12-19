export type Access = "read" | "write";

export type Type = { kind: "int" } | { kind: "reference"; access: Access; target: Type };

export type Place = { kind: "name"; name: string } | { kind: "dereference"; of: Place };

export type Expression =
    | { kind: "literal"; value: number }
    | { kind: "add"; left: Expression; right: Expression }
    | { kind: "place"; place: Place }
    | { kind: "borrow"; access: Access; place: Place };

export type Statement =
    | { kind: "declare"; mutable: boolean; name: string; value: Expression; line: number }
    | { kind: "assign"; target: Place; value: Expression; line: number }
    | { kind: "block"; body: Statement[]; line: number; endLine: number }
    // `?` is an unknown condition. Values never matter to the reference rules.
    | { kind: "if"; then: Statement[]; otherwise: Statement[] | null; line: number; thenEndLine: number; otherwiseEndLine: number }
    | { kind: "while"; body: Statement[]; line: number; endLine: number };

export type Program = { body: Statement[] };

export const intType: Type = { kind: "int" };

export function isSameType(left: Type, right: Type): boolean {
    if (left.kind === "int" || right.kind === "int") {
        return left.kind === right.kind;
    }

    return left.access === right.access && isSameType(left.target, right.target);
}

export function formatType(type: Type): string {
    if (type.kind === "int") {
        return "int";
    }

    return (type.access === "read" ? "*" : "&") + formatType(type.target);
}

export function getRootName(place: Place): string {
    return place.kind === "name" ? place.name : getRootName(place.of);
}
