item Pair = structure {
    a: int;
    b: int;
};
item touch(r: &int): int = {
    r.* = 1;
    return 0;
};
var x = 1;
val p = Pair { a = touch(&x), b = x };
