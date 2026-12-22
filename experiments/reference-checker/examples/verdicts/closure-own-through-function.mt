// Rejected: a function returns what the closure returned, and that points into the closure.
item ask(action: *() => *int): *int -> action.*, action.*.* = { return action(); };
var x = 1;
var seen = *x;
{
    val b = Box(5);
    val look = [^b] () => { return *b.*; };
    seen = ask(*look);
}
val v = seen.*;
