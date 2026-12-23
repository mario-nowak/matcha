// Rejected: the arrow says that the `data` of the room may point to `x`.
item Room = moving structure { data: *int; };
item House = moving structure { room: &Room; };
item set(house: &House -> value.*, value: *int): unit = { house.*.room.*.data = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var home = House { room = &room };
set(&home, *x);
val seen = room.data;
x = 5;
val v = seen.*;
