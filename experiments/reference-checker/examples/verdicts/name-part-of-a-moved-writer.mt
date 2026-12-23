// Rejected: the function takes a reference out of `far` and stores a part of its target in `near`. Then `near` points into `one`.
item Stock = structure { count: int; total: int; };
item Desk[numbers] = moving structure { near: &int -> numbers; far: &Stock -> numbers; };
item shift[numbers](given: &Desk[numbers], spare: &Stock -> numbers): unit = {
    val taken = replace(&given.*.far, spare);
    given.*.near = &taken.*.count;
};
var number = 1;
var one = Stock { count = 1, total = 2 };
var two = Stock { count = 3, total = 4 };
var desk = Desk { near = &number, far = &one };
shift(&desk, &two);
val nearest = &desk.near.*;
one.count = 5;
nearest.* = 6;
