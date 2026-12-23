// Rejected: `&outer` is allowed, but `x` cannot change while `seen` is in use.
item Inner[place] = moving structure { w: &int -> place; };
item Outer[r, rInner] = moving structure { r: *Inner[rInner] -> r; };
var x = 1;
val inner = Inner { w = &x };
var outer = Outer { r = *inner };
val seen = *outer.r.*.w.*;
val g = &outer;
x = 2;
val v = seen.*;
