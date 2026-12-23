// Rejected: the cell holds a write reference to `a`.
item Holder = moving structure { w: &int; };
item hold(cells: &Arena -> given.*, given: &int): &Holder -> new cells.* = { return createMutable(*cells.*, Holder { w = given }); };
var arena = Arena { used = 0 };
var a = 1;
val h = hold(&arena, &a);
a = 5;
h.*.w.* = 6;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
