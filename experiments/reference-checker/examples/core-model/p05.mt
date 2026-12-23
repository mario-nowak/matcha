item S[place] = moving structure { f: &int -> place; };
item get(p: &S): &int -> p.*.f.* = {
    return &p.*.f.*;
};
var x = 1;
var s = S { f = &x };
val r = get(&s);
r.* = 2;
s.f.* = 3;
