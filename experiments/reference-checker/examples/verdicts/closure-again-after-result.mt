// Accepted: the closure is called again after the last use of its first result.
var count = 0;
var next = () => { count = count + 1; return *count; };
val seen = next();
val v = seen.*;
next();
count = 5;
