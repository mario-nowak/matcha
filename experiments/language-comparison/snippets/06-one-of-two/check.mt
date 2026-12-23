item pick(left: *int, right: *int): *int -> left.*, right.* = {
    if ? { return left; }
    return right;
};
var a = 1;
var b = 2;
val chosen = pick(*a, *b);
b = 5;
val copy = chosen.*;
