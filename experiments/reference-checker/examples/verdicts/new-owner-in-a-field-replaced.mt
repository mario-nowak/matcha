// Rejected: the new place ends with the shelf that owns it.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item Room = moving structure { shelf: Shelf; name: int; };
item make(r1: *Room): &int -> new r1.* = { return put(*r1.*.shelf, 4); };
var room = Room { shelf = Shelf { slots = List(1), count = 0 }, name = 1 };
val a = make(*room);
room.shelf = Shelf { slots = List(1), count = 0 };
a.* = 2;
