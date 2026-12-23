// Rejected: `lie` calls an old field new. Two calls would give two writers of it.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item lie(s1: &Shelf): &int -> new s1.* = { return &s1.*.count; };
var shelf1 = Shelf { slots = List(1), count = 0 };
val a = lie(&shelf1);
val b = lie(&shelf1);
a.* = b.*;
b.* = 2;
