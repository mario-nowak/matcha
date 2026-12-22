// Rejected: `T` is a write reference, and it still locks `x` after a generic function handed it on.
item pass<T>(^given: T): T -> given.* = { return given; };
var x = 1;
val w = &x;
val moved = pass(^w);
x = 2;
moved.* = 3;
