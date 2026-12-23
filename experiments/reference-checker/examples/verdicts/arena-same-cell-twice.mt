// Rejected: two writers of one cell.
item Two[f, g] = moving structure { f: &int -> f; g: &int -> g; };
item both(cells: *Arena): Two[cells.*, cells.*] = { val c = createMutable(*cells.*, 1); return Two { f = &c.*, g = &c.* }; };
val arena = Arena { used = 0 };
val two = both(*arena);
two.f.* = 1;
two.g.* = 2;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
