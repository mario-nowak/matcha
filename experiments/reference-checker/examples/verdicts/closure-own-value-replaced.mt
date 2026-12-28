// Rejected: the result points into a box that the closure owns, and the closure gets a new value.
val b = Box(5);
val c = Box(6);
var look = [^b] () => { return *b.*; };
val seen = look();
look = [^c] () => { return *c.*; };
val v = seen.*;
