// Strict: the closure makes a new cell for each call. The checker thinks that both results may be the same cell.
val arena = Arena();
val make = () => { return createMutable(arena, 5); };
val one = make();
val two = make();
one.* = two.*;
two.* = 3;
