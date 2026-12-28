item callAndLeak(^f: () => *int): *int -> f.* = {
    val inner = f();
    return inner;
};
var mine = Box(5);
val g = [^mine] () => {
    return *mine.*;
};
val r = callAndLeak(^g);
val v = r.*;
