// Rejected: two closures from the same closure write the same place.
var count = 0;
var outer = () => { return () => { count = count + 1; return *count; }; };
var one = outer();
var two = outer();
val seen = one();
two();
val v = seen.*;
