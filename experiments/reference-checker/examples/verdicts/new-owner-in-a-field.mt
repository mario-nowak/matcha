// Accepted: the owner is a field, and the other fields stay free.
item Shelf = moving structure { slots: List<int>; count: int; };
trusted item put<T>(shelf: *Shelf, thing: T): &T -> new shelf.*;
item Room = moving structure { shelf: Shelf; name: int; };
item make(r1: *Room): &int -> new r1.* = { return put(*r1.*.shelf, 4); };
var room = Room { shelf = Shelf { slots = List(1), count = 0 }, name = 1 };
val a = make(*room);
val b = make(*room);
room.name = 3;
a.* = b.*;
b.* = room.name;
