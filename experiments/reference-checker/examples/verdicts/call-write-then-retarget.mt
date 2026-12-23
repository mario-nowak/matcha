// Rejected: `walk` changes the room behind `near` before it overwrites `near`. The signature does not say so.
item Room[place] = moving structure { data: *int -> place; };
item House[rooms, data, mine] = moving structure { near: &Room[data] -> rooms; mine: *int -> mine; };
item walk[rooms, data, mine](a: &House[rooms, data, mine], other: &Room[data] -> rooms): unit = { a.*.near.*.data = a.*.mine; a.*.near = &other.*; };
var x = 1; var y = 2;
var c2 = Room { data = *y };
var c3 = Room { data = *y };
var h = House { near = &c2, mine = *x };
walk(&h, &c3);
val q = c2.data;
x = 1;
val r = q.*;
