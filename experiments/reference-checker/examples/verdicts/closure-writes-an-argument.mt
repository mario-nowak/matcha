// Rejected: the closure writes `count`, and the function also gets a reference to it.
item ask(action: &() => int, seen: *int): int = { val a = action(); return seen.*; };
var count = 0;
var next = () => { count = count + 1; return count; };
val v = ask(&next, *count);
