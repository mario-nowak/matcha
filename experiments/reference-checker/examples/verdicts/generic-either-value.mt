// Rejected: a result of type `T` may be any `T` that the function got. So it may be `y`.
item inner<T: Copyable>(a: T, b: T): T = { return b; };
item outer<T: Copyable>(c: T, d: T): T = { return inner(c, d); };
var x = 1;
var y = 2;
val r = outer(*x, *y);
y = 2;
val v = r.*;
