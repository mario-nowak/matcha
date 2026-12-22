// Rejected: the cell holds a `T`, and here that is a reference to `a`.
item store<T: Copyable>(cells: &Arena -> value.*, value: T): *T -> new cells.* = { return create(cells.*, value); };
var arena = Arena();
var a = 1;
val cell = store(&arena, *a);
a = 5;
val v = cell.*.*;
