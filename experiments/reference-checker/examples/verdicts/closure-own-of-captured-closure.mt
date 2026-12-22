// Rejected: the outer closure returns a reference into a box that the inner one owns.
var x = 1;
var seen = *x;
{
    val b = Box(5);
    val inner = [^b] () => { return *b.*; };
    val outer = () => { return inner(); };
    seen = outer();
}
val v = seen.*;
