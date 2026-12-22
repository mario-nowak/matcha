// Accepted: the result comes from the second type, so `x` is free.
item second<T, U>(^a: T, ^b: U): U -> b.* = { return b; };
var x = 1;
var y = 2;
val p = &x;
val q = *y;
val r = second(^p, ^q);
x = 5;
val v = r.*;
