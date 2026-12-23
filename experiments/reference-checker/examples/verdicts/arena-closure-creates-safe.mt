// Strict: the closure makes a new cell for each call. The checker thinks that both results may be the same cell.
val arena = Arena { used = 0 };
val make = () => { return createMutable(*arena, 5); };
val one = make();
val two = make();
one.* = two.*;
two.* = 3;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
