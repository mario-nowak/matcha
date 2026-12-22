item S = moving structure {
    f: &int;
};
var x = 1;
var s = S { f = &x };
val r = &s.f.*;
r.* = 2;
s.f.* = 3;
