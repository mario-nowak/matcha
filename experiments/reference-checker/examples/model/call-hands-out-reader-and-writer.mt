// Rejected: the function stores a reader of `value` and returns a writer of the same place.
item split(slot: &*int -> value.*, value: &int): &int -> value.* = {
    slot.* = *value.*;
    return &value.*;
};
var x = 1;
var y = 2;
var seen = *y;
val writer = split(&seen, &x);
writer.* = 5;
val v = seen.*;
writer.* = 6;
