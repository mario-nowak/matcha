// Rejected: `lie` calls a place new that it was given.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item lie(s1: *Shelf, given: &int): &int -> new s1.* = { return given; };
var shelf1 = Shelf { slots = List(1), count = 0 };
val first = put(*shelf1, 1);
val second = lie(*shelf1, &first.*);
first.* = 2;
second.* = 3;
