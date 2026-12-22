// Rejected: a function calls the closure again while the first result is in use.
item ask(action: &() => *int): int = {
    val first = action();
    val second = action();
    return first.*;
};
var count = 0;
var next = () => { count = count + 1; return *count; };
val v = ask(&next);
