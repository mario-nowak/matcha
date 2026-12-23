// Rejected: a cell in the long-lived arena points into the short-lived one.
item Link[place] = structure { target: *int -> place; };
item cross(from: *Arena, to: &Arena): *Link[from.*] -> to.* = { val c = create(*from.*, 1); return create(*to.*, Link { target = c }); };
var keep = Arena { used = 0 };
val zero = 0;
val none = Link { target = *zero };
var seen = *none;
{ val short = Arena { used = 0 }; seen = cross(*short, &keep); }
val v = seen.*.target.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
