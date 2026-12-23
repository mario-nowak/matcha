item Link = structure { target: *int; };
item remember(arena: *Arena -> value.*, value: *int): *Link -> new arena.* = { return create(*arena.*, Link { target = value }); };
var a = 1;
val arena1 = Arena { used = 0 };
val link = remember(*arena1, *a);
a = 5;
val copy = link.*.target.*;
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
