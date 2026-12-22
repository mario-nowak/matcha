var arena = Arena();
var other = Arena();
var ar = &arena;
val c = createMutable(ar.*, 1);
ar = &other;
c.* = 2;
