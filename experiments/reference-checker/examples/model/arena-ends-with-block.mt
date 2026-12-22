// Rejected: the cell ends with its arena.
var x = 1;
var seen = *x;
{ val arena = Arena(); seen = create(arena, 5); }
val v = seen.*;
