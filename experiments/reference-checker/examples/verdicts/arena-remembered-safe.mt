// Accepted: `a` is free after the last use of the first cell.
item Link = structure { target: *int; };
item remember(cells: &Arena -> value.*, value: *int): *Link -> new cells.* = { return create(cells.*, Link { target = value }); };
var arena = Arena();
var a = 1;
var b = 2;
val link = remember(&arena, *a);
val v = link.*.target.*;
a = 5;
val link2 = remember(&arena, *b);
val v2 = link2.*.target.*;
