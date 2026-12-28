// Rejected: the cell points at a name that ends.
item Link[place] = structure { target: *int -> place; };
val arena = Arena { used = 0 };
var a = 1;
val link = createMutable(*arena, Link { target = *a });
{ val inner = 2; link.*.target = *inner; }
val v = link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
