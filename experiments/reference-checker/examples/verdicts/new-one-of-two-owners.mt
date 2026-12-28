// Accepted: the result names the owner exactly. So the other one can be replaced.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item Two = moving structure { left: Shelf; right: Shelf; };
item fromLeft(t1: *Two): &int -> new t1.*.left = { return put(*t1.*.left, 4); };
var two = Two { left = Shelf { slots = List(1), count = 0 }, right = Shelf { slots = List(1), count = 0 } };
val a = fromLeft(*two);
two.right = Shelf { slots = List(2), count = 0 };
a.* = 2;
