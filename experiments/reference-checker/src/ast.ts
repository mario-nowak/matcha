export type Access = "read" | "write";

// `Box<T>` owns one value on the heap. `b.*` is that value. A box moves, and its value is freed with it.
export type Type =
    | { kind: "int" }
    | { kind: "unit" }
    | { kind: "reference"; access: Access; target: Type }
    | { kind: "structure"; name: string }
    | { kind: "box"; target: Type }
    // `List<T>` owns a growable buffer. `[]T` and `[&]T` are slices: references to the elements of a list.
    | { kind: "list"; element: Type }
    | { kind: "slice"; access: Access; element: Type }
    // A closure. `writes`: a call writes a capture, so it needs write access. `owns`: it owns moved values.
    // A written function type such as `(int) => unit` has neither. A parameter's sign says what it may do.
    | { kind: "function"; parameters: Type[]; result: Type; writes: boolean; owns: boolean }
    // A type parameter of a generic function. Without `Copyable`, a value of it may only be moved.
    | { kind: "parameter"; name: string; copyable: boolean };

// `slice[index]` names one element. The checker cannot tell indexes apart, so every element is the same place.
export type Place = { kind: "name"; name: string } | { kind: "dereference"; of: Place } | { kind: "field"; of: Place; field: string } | { kind: "index"; of: Place; index: Expression };

export type Expression =
    | { kind: "literal"; value: number }
    | { kind: "add"; left: Expression; right: Expression }
    | { kind: "place"; place: Place }
    | { kind: "borrow"; access: Access; place: Place }
    | { kind: "structure"; typeName: string; fields: { name: string; value: Expression }[] }
    // The type pass fills in `typeArguments` for a call of a generic function.
    | { kind: "call"; callee: string; arguments: Argument[]; typeArguments?: Map<string, Type> }
    | { kind: "box"; value: Expression }
    | { kind: "list"; elements: Expression[] }
    // `items(list)` and `mutableItems(list)` borrow the elements of a list as a slice.
    | { kind: "items"; access: Access; place: Place }
    // `[^name] (x: int) => expression` or `=> { statements return expression; }`. Captures are inferred.
    | { kind: "closure"; moves: string[]; parameters: { name: string; type: Type }[]; body: Statement[]; result: Expression | null; line: number; endLine: number };

// `^place` passes a value to a `^` parameter. For a moving value it is a move.
export type Argument = { moved: boolean; value: Expression };

export type Statement =
    | { kind: "declare"; mutable: boolean; name: string; value: Expression; line: number }
    | { kind: "assign"; target: Place; value: Expression; line: number }
    | { kind: "block"; body: Statement[]; line: number; endLine: number }
    // `?` is an unknown condition. Values never matter to the reference rules.
    | { kind: "if"; then: Statement[]; otherwise: Statement[] | null; line: number; thenEndLine: number; otherwiseEndLine: number }
    | { kind: "while"; body: Statement[]; line: number; endLine: number }
    | { kind: "expression"; value: Expression; line: number }
    // `append(list, value)` may move the buffer to a larger one.
    | { kind: "append"; list: Place; value: Expression; line: number }
    // `for binding in slice { }` binds a reference to each element: `*T` from `[]T`, `&T` from `[&]T`.
    // `id` is unique per loop. The checker names the loop's hidden slice after it.
    | { kind: "for"; binding: string; iterable: Expression; body: Statement[]; line: number; endLine: number; id: number };

// An arrow says where a reference may point after the function: `-> point.*.x`. `field` limits it to one field.
export type Arrow = { field: string | null; path: string };

export type Parameter = { name: string; owned: boolean; type: Type; arrows: Arrow[] };

export type TypeParameter = { name: string; copyable: boolean };

export type FunctionDeclaration = {
    name: string;
    typeParameters: TypeParameter[];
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
    if (left.kind === "list" || right.kind === "list") {
        return left.kind === "list" && right.kind === "list" && isSameType(left.element, right.element);
    }
    if (left.kind === "slice" || right.kind === "slice") {
        return left.kind === "slice" && right.kind === "slice" && left.access === right.access && isSameType(left.element, right.element);
    }
    if (left.kind === "parameter" || right.kind === "parameter") {
        return left.kind === "parameter" && right.kind === "parameter" && left.name === right.name;
    }
    if (left.kind === "function" || right.kind === "function") {
        return (
            left.kind === "function" &&
            right.kind === "function" &&
            left.parameters.length === right.parameters.length &&
            left.parameters.every((parameter, index) => isSameType(parameter, right.parameters[index] as Type)) &&
            isSameType(left.result, right.result)
        );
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
    if (type.kind === "list") {
        return `List<${formatType(type.element)}>`;
    }
    if (type.kind === "slice") {
        return `[${type.access === "write" ? "&" : ""}]${formatType(type.element)}`;
    }
    if (type.kind === "function") {
        return `(${type.parameters.map(formatType).join(", ")}) => ${formatType(type.result)}`;
    }
    if (type.kind === "parameter") {
        return type.name;
    }

    return (type.access === "read" ? "*" : "&") + formatType(type.target);
}

export function getRootName(place: Place): string {
    return place.kind === "name" ? place.name : getRootName(place.of);
}

// Replaces type parameters with the types a call gives them.
export function substituteType(type: Type, typeArguments: Map<string, Type>): Type {
    switch (type.kind) {
        case "parameter":
            return typeArguments.get(type.name) ?? type;
        case "reference":
            return { ...type, target: substituteType(type.target, typeArguments) };
        case "box":
            return { ...type, target: substituteType(type.target, typeArguments) };
        case "list":
            return { ...type, element: substituteType(type.element, typeArguments) };
        case "slice":
            return { ...type, element: substituteType(type.element, typeArguments) };
        case "function":
            return { ...type, parameters: type.parameters.map((parameter) => substituteType(parameter, typeArguments)), result: substituteType(type.result, typeArguments) };
        default:
            return type;
    }
}
