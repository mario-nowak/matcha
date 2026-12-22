// Rejected: the same, but the program writes the place that `f` points at.
item Pair = structure { f: *int; g: *int; };
item copy<T: Copyable>(given: *T): T -> given.*.* = { return given.*; };
var x = 1;
var y = 2;
val pair = Pair { f = *x, g = *y };
val other = copy(*pair);
val f = other.f;
x = 5;
val v = f.*;
