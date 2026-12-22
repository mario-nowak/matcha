// Rejected: a generic function copies one element over another one. The caller counts all elements as one place.
item copyDown<T: Copyable>(values: [&]T): unit = { values[1] = values[0]; };
var a = 1;
var b = 2;
var refs = List(*a, *b);
copyDown(mutableItems(refs));
val s = items(refs);
val second = s[1];
a = 3;
val v = second.*;
