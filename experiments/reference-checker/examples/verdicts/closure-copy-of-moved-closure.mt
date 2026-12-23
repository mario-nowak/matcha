// Rejected: the same, but the inner closure was moved into the outer one. The checker already objects when the outer one ends.
var x = 1;
var y = 2;
val first = () => { return *y; };
var copy = first;
{
    val look = () => { return *x; };
    val outer = [^look] () => { return look; };
    copy = outer();
}
x = 2;
val seen = copy();
val v = seen.*;
