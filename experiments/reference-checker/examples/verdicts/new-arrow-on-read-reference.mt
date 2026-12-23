// Rejected: the new place keeps a reference to `x`, and the arrow of the owner says so.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item Link = structure { to: *int; };
item hide(s1: *Shelf -> x1.*, x1: *int): &Link -> new s1.* = { return put(*s1.*, Link { to = x1 }); };
var x = 1;
var shelf1 = Shelf { slots = List(1), count = 0 };
val l = hide(*shelf1, *x);
x = 2;
val v = l.*.to.*;
