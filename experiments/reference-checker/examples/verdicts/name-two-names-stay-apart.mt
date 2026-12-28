// Accepted: the type has a name for each reference. So the function cannot swap them.
item View[lefts, rights] = structure { left: *int -> lefts; right: *int -> rights; };
item turn(view: &View): unit = { view.*.left = view.*.left; };
var a = 1;
var b = 2;
var both = View { left = *a, right = *b };
turn(&both);
val left = both.left;
b = 5;
val copy = left.*;
