// Rejected: the caller calls the closure again while the result, which came through a function, is in use.
item ask(action: &() => *int): *int -> action.*, action.*.* = { return action(); };
var count = 0;
var next = () => { count = count + 1; return *count; };
val seen = ask(&next);
next();
val v = seen.*;
