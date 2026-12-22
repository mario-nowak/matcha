// Rejected: the closure sits in a structure, and the result points into a box that it owns.
item Holder = moving structure { run: () => *int; };
item give(h: *Holder): *int -> h.*, h.*.* = { val run = *h.*.run; return run(); };
var x = 1;
var seen = *x;
{
    val b = Box(4);
    val look = [^b] () => { return *b.*; };
    val holder = Holder { run = look };
    seen = give(*holder);
}
val v = seen.*;
