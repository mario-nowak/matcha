// Rejected: after the call, `target` may point to `a` or to `b`.
item View[numbers] = structure { target: *int -> numbers; };
item show[numbers](changed: &View[numbers], value: *int -> numbers): unit = { if ? { changed.*.target = value; } };
var a = 1;
var b = 2;
var view = View { target = *a };
show(&view, *b);
a = 5;
val copy = view.target.*;
