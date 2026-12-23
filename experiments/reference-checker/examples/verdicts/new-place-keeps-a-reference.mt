// Rejected: the new place keeps a reference to `x`, and the brackets of the result say so.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item Link[place] = structure { to: *int -> place; };
item hide(s1: *Shelf, x1: *int): &Link[x1.*] -> new s1.* = { return put(*s1.*, Link { to = x1 }); };
var x = 1;
var shelf1 = Shelf { slots = List(1), count = 0 };
val l = hide(*shelf1, *x);
x = 2;
val v = l.*.to.*;
