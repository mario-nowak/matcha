item Holder = structure {
    seen: *int;
};
var a = 1;
var b = 2;
var h = Holder { seen = *a };
val peek = () => {
    return *h.seen;
};
val r = peek();
h.seen = *b;
a = 5;
val v = r.*.*;
