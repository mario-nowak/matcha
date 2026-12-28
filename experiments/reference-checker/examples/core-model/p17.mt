item callThrough(f: &() => *int): *int -> f.*, f.*.* = {
    val inner = f();
    return inner;
};
var mine = Box(5);
var other = Box(6);
var g = [^mine] () => {
    return *mine.*;
};
val r = callThrough(&g);
g = [^other] () => {
    return *other.*;
};
val v = r.*;
