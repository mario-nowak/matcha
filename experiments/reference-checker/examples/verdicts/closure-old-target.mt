// Rejected: the closure keeps the place that `w` pointed at when the closure was made.
var a = 1;
var b = 2;
var w = &a;
var bump = () => { w.* = w.* + 1; };
w = &b;
a = 7;
bump();
