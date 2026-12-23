// Rejected: the cell still reads `a`.
item Link[place] = structure { target: *int -> place; };
item remember(cells: &Arena, value: *int): *Link[value.*] -> new cells.* = { return create(*cells.*, Link { target = value }); };
var arena = Arena { used = 0 };
var a = 1;
val link = remember(&arena, *a);
a = 5;
val v = link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
