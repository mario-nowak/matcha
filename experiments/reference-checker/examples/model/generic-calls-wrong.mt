// Rejected: the inner call may give back `d`, and the arrow of the outer function names only `c`.
item inner<T: Copyable>(a: T, b: T): T -> a.*, b.* = { return b; };
item outer<T: Copyable>(c: T, d: T): T -> c.* = { return inner(c, d); };
var x = 1;
var y = 2;
val r = outer(*x, *y);
y = 2;
val v = r.*;
