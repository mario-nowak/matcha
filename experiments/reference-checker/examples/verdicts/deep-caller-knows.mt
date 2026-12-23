// Rejected: `value` and the `data` of the room have the same place, so `data` may point to `x`.
item Room[place] = moving structure { data: *int -> place; };
item House[rooms, data] = moving structure { room: &Room[data] -> rooms; };
item set[rooms, data](house: &House[rooms, data], value: *int -> data): unit = { house.*.room.*.data = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var home = House { room = &room };
set(&home, *x);
val seen = room.data;
x = 5;
val v = seen.*;
