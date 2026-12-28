// Rejected: the closure changes `count` while its first result still reads it.
var count = 0;
var next = () => { count = count + 1; return *count; };
val seen = next();
next();
val v = seen.*;
