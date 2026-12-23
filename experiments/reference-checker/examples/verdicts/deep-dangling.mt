// Rejected: the room still points to `inner` after its end.
item Room = moving structure { data: *int; };
item House = moving structure { room: &Room; };
item set(house: &House -> value.*, value: *int): unit = { house.*.room.*.data = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var home = House { room = &room };
{ val inner = 3; set(&home, *inner); }
val v = room.data.*;
