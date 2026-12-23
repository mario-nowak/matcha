// Rejected: the cell still reads `a`.
item Link = structure { target: *int; };
item remember(cells: &Arena -> value.*, value: *int): *Link -> new cells.* = { return create(*cells.*, Link { target = value }); };
var arena = Arena { used = 0 };
var a = 1;
val link = remember(&arena, *a);
a = 5;
val v = link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
