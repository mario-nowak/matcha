// Rejected: the function drops the old arena with all its cells.
item reset(cells: &Arena): unit = { cells.* = Arena { used = 0 }; };
var arena = Arena { used = 0 };
val cell = create(*arena, 5);
reset(&arena);
val v = cell.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
