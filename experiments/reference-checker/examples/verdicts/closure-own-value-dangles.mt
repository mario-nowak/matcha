// Rejected: the result points into a box that the closure owns, and the closure ends.
var x = 1;
var seen = *x;
{
    val b = Box(5);
    val look = [^b] () => { return *b.*; };
    seen = look();
}
val v = seen.*;
