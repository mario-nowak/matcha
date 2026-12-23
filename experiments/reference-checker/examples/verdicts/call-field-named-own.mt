// Rejected: `walk` stores `own` in the room. A field may have any name, also one that the checker uses inside.
item Room[place] = moving structure { data: *int -> place; };
item House[near, nearInner, own] = moving structure { near: &Room[nearInner] -> near; own: *int -> own; };
item walk(house: &House): unit = { house.*.near.*.data = house.*.own; };
var x = 1;
var y = 2;
var room = Room { data = *y };
var home = House { near = &room, own = *x };
walk(&home);
val seen = room.data;
x = 1;
val v = seen.*;
