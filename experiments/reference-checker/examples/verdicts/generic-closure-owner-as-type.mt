// Rejected: `T` is a closure that owns a box, and the result points into that box.
item pass<T>(^given: T): T -> given.* = { return given; };
var x = 1;
var seen = *x;
{
    val b = Box(4);
    val look = [^b] () => { return *b.*; };
    val same = pass(^look);
    seen = same();
}
val v = seen.*;
