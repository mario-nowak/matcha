// Rejected: the cell holds a `T`, and here that is a reference to `a`.
item store<T: Copyable>(cells: &Arena -> value.*, value: T): *T -> new cells.* = { return create(*cells.*, value); };
var arena = Arena { used = 0 };
var a = 1;
val cell = store(&arena, *a);
a = 5;
val v = cell.*.*;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
