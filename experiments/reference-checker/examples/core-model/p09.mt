item Pair = structure {
    a: int;
    b: int;
};
var x = 1;
var touch = (r: &int) => {
    r.* = 1;
    return 0;
};
val p = Pair { a = touch(&x), b = x };
