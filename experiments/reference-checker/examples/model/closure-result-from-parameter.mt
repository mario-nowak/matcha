// Rejected: a closure cannot return a reference that it got as an argument. Its type has no arrows.
val same = (r: *int) => { return r; };
var x = 1;
val seen = same(*x);
x = 2;
val v = seen.*;
