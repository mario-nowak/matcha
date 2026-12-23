// Accepted: the copy keeps its two references apart, so `y` is free while only `f` is in use.
item Pair[f, g] = structure { f: *int -> f; g: *int -> g; };
item copy<T: Copyable>(given: *T): T = { return given.*; };
var x = 1;
var y = 2;
val pair = Pair { f = *x, g = *y };
val other = copy(*pair);
val f = other.f;
y = 5;
val v = f.*;
