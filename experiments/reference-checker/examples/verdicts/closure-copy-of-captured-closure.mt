// Rejected: the result is a copy of a captured closure, and it still locks what that closure captured.
var x = 1;
val look = () => { return *x; };
val outer = () => { return look; };
val copy = outer();
x = 2;
val seen = copy();
val v = seen.*;
