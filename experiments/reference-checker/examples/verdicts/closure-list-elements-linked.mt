// Rejected: a closure links two elements of a captured list.
var x = 1;
var y = 2;
var l = List(&x, &y);
var link = () => { val s = mutableItems(l); s[1] = &s[0].*; };
link();
val t = mutableItems(l);
t[0].* = 5;
t[1].* = 6;
