item Link[place] = structure { target: *int -> place; };

item remember(arena: *Arena, value: *int): *Link[value.*] -> new arena.* ! OutOfMemory =
    try arena.*.create(Link { target = value });

var a = 1;
var arena = Arena.empty(allocator);
defer free(^arena);
val link = try remember(*arena, *a);
a = 5;
val copy = link.*.target.*;
