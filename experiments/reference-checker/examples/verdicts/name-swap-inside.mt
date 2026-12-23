// Rejected: the function swaps two references of one structure. The signature leaves the names out, but both have the same one.
item View[numbers] = structure { left: *int -> numbers; right: *int -> numbers; };
item turn(view: &View): unit = { val kept = view.*.left; view.*.left = view.*.right; view.*.right = kept; };
var a = 1;
var b = 2;
var both = View { left = *a, right = *b };
turn(&both);
val left = both.left;
b = 5;
val copy = left.*;
