// Rejected: a closure in a box still locks what it captured.
var x = 1;
val look = () => { return *x; };
var boxed = Box(look);
val inner = *boxed.*;
val seen = inner();
x = 2;
val v = seen.*;
