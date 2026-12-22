// Accepted: two write references change places, and each of them keeps its target for itself.
item swap<T>(a: &T -> b.*.*, spare.*, b: &T -> a.*.*, ^spare: T): T -> spare.*, a.*.*, b.*.* = {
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
one.* = 6;
two.* = 7;
left.* = 8;
x = 1;
y = 2;
