item Holder = moving structure {
    inner: Box<int>;
};
item leak(^h: Holder): *int -> h.inner.* = {
    return *h.inner.*;
};
var mine = Holder { inner = Box(1) };
val r = leak(^mine);
val v = r.*;
