// Rejected: `walk` changes the room behind `a.near` before it moves `a` away.
item Room[place] = moving structure { data: *int -> place; };
item House[rooms, data, mine] = moving structure { near: &Room[data] -> rooms; mine: *int -> mine; };
item walk(^a: House): unit = { a.near.*.data = a.mine; val gone = a; };
var x = 1; var y = 2;
var c2 = Room { data = *y };
var h = House { near = &c2, mine = *x };
walk(^h);
val q = c2.data;
x = 1;
val r = q.*;
