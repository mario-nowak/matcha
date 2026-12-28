// Accepted: `a` is free after the last use of the first cell.
item Link[place] = structure { target: *int -> place; };
item remember(cells: &Arena, value: *int): *Link[value.*] -> new cells.* = { return create(*cells.*, Link { target = value }); };
var arena = Arena { used = 0 };
var a = 1;
var b = 2;
val link = remember(&arena, *a);
val v = link.*.target.*;
a = 5;
val link2 = remember(&arena, *b);
val v2 = link2.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
