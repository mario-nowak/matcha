// Rejected: `walk` changes the room behind `near` before it overwrites `near`. The signature does not say so.
item Room = moving structure { data: *int; };
item House = moving structure { near: &Room; mine: *int; };
item walk(a: &House { near -> other.* }, other: &Room): unit = { a.*.near.*.data = a.*.mine; a.*.near = &other.*; };
var x = 1; var y = 2;
var c2 = Room { data = *y };
var c3 = Room { data = *y };
var h = House { near = &c2, mine = *x };
walk(&h, &c3);
val q = c2.data;
x = 1;
val r = q.*;
