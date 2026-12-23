// Rejected: `hook` is passed by value, but the caller still sees the place behind its reference.
item Hook[slots, numbers] = moving structure { slot: &(*int -> numbers) -> slots; };
item fill[slots, numbers](^given: Hook[slots, numbers], value: *int -> numbers): unit = { given.slot.* = value; };
var a = 1;
var b = 2;
var number = *a;
val hook = Hook { slot = &number };
fill(^hook, *b);
b = 5;
val copy = number.*;
