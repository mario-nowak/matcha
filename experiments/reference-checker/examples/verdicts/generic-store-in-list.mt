// Rejected: the list holds the new write reference, so it locks `y`.
item put<T>(list: &List<T> -> given.*, ^given: T): unit = { append(list.*, given); };
var x = 1;
var y = 2;
var refs = List(&x);
val w = &y;
put(&refs, ^w);
y = 5;
for r in mutableItems(refs) { r.*.* = 1; }
