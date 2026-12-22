// Rejected: `&outer` is allowed, but `x` cannot change while `seen` is in use.
item Inner = moving structure { w: &int; };
item Outer = moving structure { r: *Inner; };
var x = 1;
val inner = Inner { w = &x };
var outer = Outer { r = *inner };
val seen = *outer.r.*.w.*;
val g = &outer;
x = 2;
val v = seen.*;
