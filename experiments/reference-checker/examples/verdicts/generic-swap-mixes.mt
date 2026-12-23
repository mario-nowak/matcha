// Rejected: the function can move each `T` to each other place of a `T`. So `one` may write `y`.
item swap<T>(a: &T, b: &T, ^spare: T): T = {
    val first = replace(&a.*, spare);
    val second = replace(&b.*, first);
    return replace(&a.*, second);
};
var x = 1;
var y = 2;
var z = 3;
var one = &x;
var two = &y;
val extra = &z;
val left = swap(&one, &two, ^extra);
y = 5;
one.* = 6;
