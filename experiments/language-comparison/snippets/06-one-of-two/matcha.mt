item pick(left: *int, right: *int): *int -> left.*, right.* =
    if left.* < right.* { left } else { right };

var a = 1;
var b = 2;
val chosen = pick(*a, *b);
b = 5;
val copy = chosen.*;
