// Rejected: a function stores a closure, and its signature does not say so.
item keep(kept: &List<() => int>, ^value: () => int): unit = { append(kept.*, value); };
var x = 1;
var y = 2;
val first = () => { return y; };
val second = () => { return x; };
var list = List(first);
keep(&list, ^second);
x = 3;
for f in items(list) { val v = f(); }
