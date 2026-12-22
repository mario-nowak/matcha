// Rejected: two writers of one cell.
item Two = moving structure { f: &int; g: &int; };
item both(cells: *Arena): Two -> cells.* = { val c = createMutable(cells.*, 1); return Two { f = &c.*, g = &c.* }; };
val arena = Arena();
val two = both(*arena);
two.f.* = 1;
two.g.* = 2;
