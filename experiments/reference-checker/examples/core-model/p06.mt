item S[place] = moving structure { f: &int -> place; };
var x = 1;
var s = S { f = &x };
val r = &s.f.*;
r.* = 2;
s.f.* = 3;
