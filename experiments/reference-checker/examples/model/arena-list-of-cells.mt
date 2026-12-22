// Accepted: a list of cells from the same arena, all of them writable.
val arena = Arena();
var cells = List(createMutable(arena, 1));
while ? { append(cells, createMutable(arena, 2)); }
for c in mutableItems(cells) { c.*.* = 3; }
free(cells);
