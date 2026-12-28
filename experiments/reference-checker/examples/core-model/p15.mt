item callThrough(f: &() => *int): *int -> f.* = {
    val inner = f();
    return inner;
};
var mine = Box(5);
var g = [^mine] () => {
    return *mine.*;
};
val r = callThrough(&g);
g = () => {
    return *mine.*;
};
val v = r.*;
