// Rejected: the closure owns a write reference to `x`. A function hands the closure back, and it still locks `x` alone.
item pass(^given: () => *int): () => *int -> given.* = { return given; };
var x = 1;
val w = &x;
val look = [^w] () => { return *w.*; };
val passed = pass(^look);
val seen = x;
val again = passed();
val v = again.*;
