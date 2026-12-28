// Accepted: `Shelf` is not an arena, but `put` makes new places in it. Its fields stay free.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
var shelf1 = Shelf { slots = List(1), count = 0 };
val a = put(*shelf1, 1);
val b = put(*shelf1, 2);
shelf1.count = 5;
append(shelf1.slots, 3);
a.* = b.*;
b.* = shelf1.count;
