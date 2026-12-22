// Rejected: a swap needs arrows on both parameters.
item swap<T>(a: &T, b: &T, ^spare: T): T -> spare.*, a.*.*, b.*.* = {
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
