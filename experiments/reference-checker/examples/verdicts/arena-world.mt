// Rejected: the arena is a field of a structure, and its cell still reads `a`.
item Link[place] = structure { target: *int -> place; };
item World = moving structure { arena: Arena; count: int; };
item add(to: &World, value: *int): *Link[value.*] -> to.*.arena = {
    to.*.count = 1;
    return create(*to.*.arena, Link { target = value });
};
var world = World { arena = Arena { used = 0 }, count = 0 };
var a = 1;
val link = add(&world, *a);
a = 3;
val v = link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
