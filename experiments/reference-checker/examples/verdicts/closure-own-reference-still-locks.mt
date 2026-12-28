// Rejected: a reference that was moved into a closure still locks its target.
var x = 1;
val r = *x;
val look = [^r] () => { return r; };
val seen = look();
x = 3;
val v = seen.*;
