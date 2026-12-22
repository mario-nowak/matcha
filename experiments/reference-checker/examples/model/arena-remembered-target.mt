// Rejected: the cell still reads `a`.
item Link = structure { target: *int; };
item remember(cells: &Arena -> value.*, value: *int): *Link -> new cells.* = { return create(cells.*, Link { target = value }); };
var arena = Arena();
var a = 1;
val link = remember(&arena, *a);
a = 5;
val v = link.*.target.*;
