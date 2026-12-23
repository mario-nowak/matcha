item View = structure { target: *int; };

var a = 1;
var b = 2;
var view = View { target = *a };
val before = view.target.*;
view.target = *b;
a = 5;
val after = view.target.*;
