export type Access = "read" | "write";

// A place that a signature or a type names. It is a name that the function or the type declares, such as `source`, or in a
// result also a path from a parameter, such as `stock.*.count`. `fresh`: `new arena.*`, a new hidden place of the owner.
export type NamedPlace = { path: string; fresh: boolean };

// `places` on a reference, a slice or a closure says where it points: `*int -> source`. Several places mean any of them.
// `places` on a structure fill in the names that the structure declares: `View[source]`. Only declarations have `places`.
// `Box<T>` owns one value on the heap. `b.*` is that value. A box moves, and its value is freed with it.
export type Type =
    | { kind: "int" }
    | { kind: "unit" }
    | { kind: "reference"; access: Access; target: Type; places?: NamedPlace[] }
    | { kind: "structure"; name: string; places?: NamedPlace[] }
    | { kind: "box"; target: Type }
    // `List<T>` owns a growable buffer. `[]T` and `[&]T` are slices: references to the elements of a list.
    | { kind: "list"; element: Type }
    | { kind: "slice"; access: Access; element: Type; places?: NamedPlace[] }
    // A closure. `writes`: a call writes a capture, so it needs write access. `owns`: it owns moved values.
    // A written function type such as `(int) => unit` has neither. A parameter's sign says what it may do.
    | { kind: "function"; parameters: Type[]; result: Type; writes: boolean; owns: boolean; places?: NamedPlace[] }
    // A type parameter of a generic function. Without `Copyable`, a value of it may only be moved.
    | { kind: "parameter"; name: string; copyable: boolean }
    // A resource: `open()` creates one, and `close(name)` must consume it on every path.
    | { kind: "file" }
    // Memory that a value owns, but that its type does not show, as in an arena. A structure gets a field `^hidden` of this
    // type if a trusted function makes new places in it. No program can write the name of the field.
    | { kind: "hidden" };

// `slice[index]` names one element. The checker cannot tell indexes apart, so every element is the same place.
export type Place = { kind: "name"; name: string } | { kind: "dereference"; of: Place } | { kind: "field"; of: Place; field: string } | { kind: "index"; of: Place; index: Expression };

export type Expression =
    | { kind: "literal"; value: number }
    | { kind: "add"; left: Expression; right: Expression }
    | { kind: "place"; place: Place }
    | { kind: "borrow"; access: Access; place: Place }
    | { kind: "structure"; typeName: string; fields: { name: string; value: Expression }[] }
    // The type pass fills in `typeArguments` for a call of a generic function.
    // `id` is unique per call. The checker names a new place after it.
    | { kind: "call"; callee: string; arguments: Argument[]; typeArguments?: Map<string, Type>; id: number }
    | { kind: "box"; value: Expression }
    | { kind: "list"; elements: Expression[] }
    // `items(list)` and `mutableItems(list)` borrow the elements of a list as a slice.
    | { kind: "items"; access: Access; place: Place }
    // `[^name] (x: int) => expression` or `=> { statements return expression; }`. Captures are inferred.
    | { kind: "closure"; moves: string[]; parameters: { name: string; type: Type }[]; body: Statement[]; result: Expression | null; line: number; endLine: number }
    | { kind: "open" }
    // `size(place)` reads a file.
    | { kind: "size"; place: Place }
    // `replace(&place, value)` writes `value` into `place` and gives back the old value.
    | { kind: "replace"; place: Place; value: Expression }
    | { kind: "hidden" }
    // The body of a trusted function: moves the value into a new hidden place of the owner, and gives a reference to it.
    | { kind: "create"; access: Access; owner: Place; value: Expression; id: number }
    // `Shape.Circle(value)` builds a union value of the case `Circle`.
    | { kind: "variant"; typeName: string; caseName: string; value: Expression }
    // `try call(...)`: if the called function fails, the caller fails at this point too.
    | { kind: "try"; call: Extract<Expression, { kind: "call" }> };

// `^place` passes a value to a `^` parameter. For a moving value it is a move.
export type Argument = { moved: boolean; value: Expression };

export type Statement =
    | { kind: "declare"; mutable: boolean; name: string; value: Expression; line: number }
    | { kind: "assign"; target: Place; value: Expression; line: number }
    | { kind: "block"; body: Statement[]; line: number; endLine: number }
    // `?` is an unknown condition. Values never matter to the reference rules.
    | { kind: "if"; then: Statement[]; otherwise: Statement[] | null; line: number; thenEndLine: number; otherwiseEndLine: number }
    | { kind: "while"; body: Statement[]; line: number; endLine: number }
    // The type pass fills in `valueType`: the type of the value that the statement drops.
    | { kind: "expression"; value: Expression; line: number; valueType?: Type }
    // `append(list, value)` may move the buffer to a larger one.
    | { kind: "append"; list: Place; value: Expression; line: number }
    // `for binding in slice { }` binds a reference to each element: `*T` from `[]T`, `&T` from `[&]T`.
    // `id` is unique per loop. The checker names the loop's hidden slice after it.
    // `for binding in drain(list) { }` moves the list, then moves each element out into `binding`.
    | { kind: "for"; binding: string; iterable: Expression; body: Statement[]; line: number; endLine: number; id: number; drain: boolean }
    // `free(name)` frees the memory that a name owns. `close(name)` closes a file.
    | { kind: "free"; name: string; line: number }
    | { kind: "close"; name: string; line: number }
    // `defer free(name);` runs the statement at the end of the enclosing block, after its other statements.
    // `errdefer free(name);` (`onError`) runs it only when the block is left through an error.
    | { kind: "defer"; statement: Extract<Statement, { kind: "free" | "close" }>; line: number; onError: boolean }
    // `return value;` or `return;` before the end of a body. The final `return` of a body stays in `result`.
    | { kind: "return"; value: Expression | null; line: number }
    // `fail;` leaves the function with an error.
    | { kind: "fail"; line: number }
    // `match place { A(a) => { } B(b) => { } }` binds a reference to the payload of the active case.
    // `match &place` binds write references.
    | { kind: "match"; access: Access; place: Place; arms: MatchArm[]; line: number; endLine: number };

export type MatchArm = { caseName: string; binding: string; body: Statement[]; line: number; endLine: number };

export type Parameter = { name: string; owned: boolean; type: Type };

export type TypeParameter = { name: string; copyable: boolean };

export type FunctionDeclaration = {
    name: string;
    // `trusted item create<T>(owner: *Arena, value: T): *T -> new owner.*;` has no written body. The parser adds one for the interpreter.
    trusted: boolean;
    typeParameters: TypeParameter[];
    // The names in `[source]`. References with the same name point into the same places.
    places: string[];
    parameters: Parameter[];
    resultType: Type;
    body: Statement[];
    // The final `return`, if the function returns a value.
    result: Expression | null;
    // `!` after the result: the function may fail.
    fallible: boolean;
    line: number;
    resultLine: number;
    endLine: number;
};

// A `moving structure` must not be copied: an assignment moves it.
// A `union` has one field for each case, and only one case is active. Its type is a `structure` type with its name.
// `places`: `structure View[source]` has a name for each group of references in it that may point into the same places.
export type StructureDeclaration = { name: string; places: string[]; moving: boolean; union: boolean; fields: { name: string; type: Type }[]; line: number };

// `explicitFrees`: the program starts with `explicit frees;`, so memory must be freed with `free` on every path.
export type Program = { explicitFrees: boolean; structures: StructureDeclaration[]; functions: FunctionDeclaration[]; body: Statement[] };

export const intType: Type = { kind: "int" };

export function isSameType(left: Type, right: Type): boolean {
    if (left.kind === "int" || right.kind === "int" || left.kind === "unit" || right.kind === "unit" || left.kind === "file" || right.kind === "file" || left.kind === "hidden" || right.kind === "hidden") {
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
    if (type.kind === "file" || type.kind === "hidden") {
        return type.kind === "file" ? "File" : "hidden places";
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

const formatPlaces = (places: NamedPlace[]): string => places.map(({ path, fresh }) => `${fresh ? "new " : ""}${path}`).join(", ");

// The type as a declaration writes it, with the places that it names.
export function formatDeclaredType(type: Type): string {
    const formatInner = (inner: Type): string => {
        const text = formatDeclaredType(inner);

        // `*(*int -> near) -> far`: the last arrow belongs to the outer reference.
        return (inner.kind === "reference" || inner.kind === "slice" || inner.kind === "function") && inner.places ? `(${text})` : text;
    };
    const arrow = type.kind !== "structure" && "places" in type && type.places ? ` -> ${formatPlaces(type.places)}` : "";
    switch (type.kind) {
        case "reference":
            return `${type.access === "read" ? "*" : "&"}${formatInner(type.target)}${arrow}`;
        case "slice":
            return `[${type.access === "write" ? "&" : ""}]${formatInner(type.element)}${arrow}`;
        case "function":
            return `${formatType(type)}${arrow}`;
        case "box":
            return `Box<${formatDeclaredType(type.target)}>`;
        case "list":
            return `List<${formatDeclaredType(type.element)}>`;
        case "structure":
            return `${type.name}${type.places ? `[${formatPlaces(type.places)}]` : ""}`;
        default:
            return formatType(type);
    }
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
