item leak(^b: Box<int>): *int -> b.* = {
    return *b.*;
};
var mine = Box(1);
val r = leak(^mine);
val v = r.*;
