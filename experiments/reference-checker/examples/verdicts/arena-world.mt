// Rejected: the arena is a field of a structure, and its cell still reads `a`.
item Link = structure { target: *int; };
item World = moving structure { arena: Arena; count: int; };
item add(to: &World { arena -> value.* }, value: *int): *Link -> to.*.arena = {
    to.*.count = 1;
    return create(to.*.arena, Link { target = value });
};
var world = World { arena = Arena(), count = 0 };
var a = 1;
val link = add(&world, *a);
a = 3;
val v = link.*.target.*;
