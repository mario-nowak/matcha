// Rejected: a closure that calls another closure counts as a user of everything behind it.
var x = 1;
var inner = () => { x = x + 1; return *x; };
var outer = () => { return inner(); };
val seen = outer();
outer();
val v = seen.*;
