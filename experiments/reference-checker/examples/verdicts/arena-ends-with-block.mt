// Rejected: the cell ends with its arena.
var x = 1;
var seen = *x;
{ val arena = Arena { used = 0 }; seen = create(*arena, 5); }
val v = seen.*;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
