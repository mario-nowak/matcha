// Rejected: the signature names both ways, so the caller sees the conflict.
item hand(slot: &&int -> b.*, b: &int): *int -> b.*, slot.*.* = {
    slot.* = b;
    return *slot.*.*;
};
var x = 1;
var y = 2;
var w = &x;
val seen = hand(&w, &y);
w.* = 5;
val v = seen.*;
