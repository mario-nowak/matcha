// Rejected: the function hands out a writer of a cell, and another cell reads it.
item Link = structure { target: *int; };
item Out = moving structure { link: *Link; w: &int; };
item make(cells: *Arena): Out -> cells.* = { val c = createMutable(*cells.*, 1); val l = create(*cells.*, Link { target = *c.* }); return Out { link = l, w = c }; };
val arena = Arena { used = 0 };
val out = make(*arena);
out.w.* = 5;
val v = out.link.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
