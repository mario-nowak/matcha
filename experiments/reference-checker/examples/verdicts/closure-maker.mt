// Rejected: a closure that a function made still locks what it captured.
item make(p: *int): () => int -> p.* = { return () => { return p.*; }; };
var x = 1;
val look = make(*x);
x = 2;
val v = look();
