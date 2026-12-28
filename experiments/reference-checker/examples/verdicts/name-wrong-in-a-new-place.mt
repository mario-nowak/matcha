// Rejected: the brackets say that the link points to `near`, but it points to `far`.
item Link[place] = structure { target: *int -> place; };
item remember(arena: *Arena, near: *int, far: *int): *Link[near.*] -> new arena.* = { return create(*arena.*, Link { target = far }); };
var a = 1;
var b = 2;
val memory = Arena { used = 0 };
val link = remember(*memory, *a, *b);
b = 5;
val copy = link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
