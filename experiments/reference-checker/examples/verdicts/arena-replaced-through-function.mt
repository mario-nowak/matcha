// Rejected: the function drops the old arena with all its cells.
item reset(cells: &Arena): unit = { cells.* = Arena(); };
var arena = Arena();
val cell = create(arena, 5);
reset(&arena);
val v = cell.*;
