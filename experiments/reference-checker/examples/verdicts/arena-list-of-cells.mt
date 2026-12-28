// Accepted: a list of cells from the same arena, all of them writable.
val arena = Arena { used = 0 };
var cells = List(createMutable(*arena, 1));
while ? { append(cells, createMutable(*arena, 2)); }
for c in mutableItems(cells) { c.*.* = 3; }
free(cells);

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
