// Accepted: the old and the new value have different targets.
item take<T>(slot: &T -> given.*, ^given: T): T -> slot.*.* = { return replace(&slot.*, given); };
var x = 1;
var y = 2;
var w = &x;
val next = &y;
val old = take(&w, ^next);
old.* = 5;
w.* = 6;
x = 1;
y = 2;
