var arena = Arena { used = 0 };
var other = Arena { used = 0 };
var ar = &arena;
val c = createMutable(*ar.*, 1);
ar = &other;
c.* = 2;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
