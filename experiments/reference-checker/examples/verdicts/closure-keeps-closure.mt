// Rejected: a function stores the closure in a list, and the list then locks `x`.
item keep[keptTarget](kept: &List<() => int -> keptTarget>, ^value: () => int -> keptTarget): unit = { append(kept.*, value); };
var x = 1;
var y = 2;
val first = () => { return y; };
val second = () => { return x; };
var list = List(first);
keep(&list, ^second);
x = 3;
for f in items(list) { val v = f(); }
