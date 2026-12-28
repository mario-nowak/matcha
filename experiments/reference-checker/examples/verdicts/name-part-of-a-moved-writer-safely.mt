// Strict: the same function. The caller changes `total`, which nobody uses. But `far` may still point to `one`.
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
one.total = 5;
desk.far.*.total = 6;
