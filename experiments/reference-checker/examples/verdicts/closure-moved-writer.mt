// Rejected: the closure writes through a reference that was moved in, so a second call conflicts with the first result.
var x = 1;
val w = &x;
var set = [^w] () => { w.* = 8; return *w.*; };
val first = set();
val second = set();
val v = first.*;
