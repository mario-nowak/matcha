// Rejected: the cell holds a write reference to `a`.
item Holder = moving structure { w: &int; };
item hold(cells: &Arena -> given.*, given: &int): &Holder -> new cells.* = { return createMutable(cells.*, Holder { w = given }); };
var arena = Arena();
var a = 1;
val h = hold(&arena, &a);
a = 5;
h.*.w.* = 6;
