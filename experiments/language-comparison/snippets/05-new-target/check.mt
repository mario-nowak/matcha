item View[place] = structure { value: *int -> place; };
var a = 1;
var b = 2;
var view = View { value = *a };
val before = view.value.*;
view.value = *b;
a = 5;
val after = view.value.*;
