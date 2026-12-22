// Rejected: the cell points at a name that ends.
item Link = structure { target: *int; };
val arena = Arena();
var a = 1;
val link = createMutable(arena, Link { target = *a });
{ val inner = 2; link.*.target = *inner; }
val v = link.*.target.*;
