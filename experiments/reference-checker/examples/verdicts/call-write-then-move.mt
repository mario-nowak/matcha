// Rejected: `walk` changes the room behind `a.near` before it moves `a` away.
item Room = moving structure { data: *int; };
item House = moving structure { near: &Room; mine: *int; };
item walk(^a: House): unit = { a.near.*.data = a.mine; val gone = a; };
var x = 1; var y = 2;
var c2 = Room { data = *y };
var h = House { near = &c2, mine = *x };
walk(^h);
val q = c2.data;
x = 1;
val r = q.*;
