// Rejected: the room still points to `inner` after its end.
item Room[place] = moving structure { data: *int -> place; };
item House[room, roomInner] = moving structure { room: &Room[roomInner] -> room; };
item set[room, roomInner](house: &House[room, roomInner], value: *int -> roomInner): unit = { house.*.room.*.data = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var home = House { room = &room };
{ val inner = 3; set(&home, *inner); }
val v = room.data.*;
