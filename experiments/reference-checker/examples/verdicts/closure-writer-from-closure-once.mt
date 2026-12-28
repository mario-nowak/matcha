// Accepted: the first closure is done before the second one is made.
var count = 0;
var outer = () => { return () => { count = count + 1; return *count; }; };
var one = outer();
val seen = one();
val v = seen.*;
var two = outer();
two();
