// Strict: the result is a copy of a reference that was moved into the closure. The checker thinks that it may point into the closure.
var x = 1;
var y = 2;
var seen = *y;
{
    val r = *x;
    val look = [^r] () => { return r; };
    seen = look();
}
val v = seen.*;
x = 3;
