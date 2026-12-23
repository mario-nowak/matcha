// Rejected: the same, but the signature gives the two references no common place.
item Hook[slots, numbers] = moving structure { slot: &(*int -> numbers) -> slots; };
item fill(^given: Hook, value: *int): unit = { given.slot.* = value; };
var a = 1;
var b = 2;
var number = *a;
val hook = Hook { slot = &number };
fill(^hook, *b);
b = 5;
val copy = number.*;
