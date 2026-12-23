// Rejected: two writers of one cell.
item Two = moving structure { f: &int; g: &int; };
item both(cells: *Arena): Two -> cells.* = { val c = createMutable(*cells.*, 1); return Two { f = &c.*, g = &c.* }; };
val arena = Arena { used = 0 };
val two = both(*arena);
two.f.* = 1;
two.g.* = 2;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
