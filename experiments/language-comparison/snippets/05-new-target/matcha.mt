item View[place] = structure { target: *int -> place; };

var a = 1;
var b = 2;
var view = View { target = *a };
val before = view.target.*;
view.target = *b;
a = 5;
val after = view.target.*;
