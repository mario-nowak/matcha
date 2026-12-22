// Accepted: the same, but the closure is called again after the last use of the result.
item ask(action: &() => *int): *int -> action.*, action.*.* = { return action(); };
var count = 0;
var next = () => { count = count + 1; return *count; };
val seen = ask(&next);
val v = seen.*;
next();
count = 4;
