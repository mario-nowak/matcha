// The arena, written in the language itself. The checker knows nothing about it. It only sees the `new` places.
export const arenaLibrary = [
    "item Arena = moving structure { used: int; };",
    "trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;",
    "trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;",
];
