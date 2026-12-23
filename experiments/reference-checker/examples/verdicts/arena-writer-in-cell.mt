// Rejected: the cell holds a write reference to `a`.
item Holder[place] = moving structure { w: &int -> place; };
item hold(cells: &Arena, given: &int): &Holder[given.*] -> new cells.* = { return createMutable(*cells.*, Holder { w = given }); };
var arena = Arena { used = 0 };
var a = 1;
val h = hold(&arena, &a);
a = 5;
h.*.w.* = 6;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
