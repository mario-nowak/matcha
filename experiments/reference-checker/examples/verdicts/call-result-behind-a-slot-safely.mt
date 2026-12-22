// Accepted: the signature names both ways, and the caller writes after the last read.
item hand(slot: &&int -> b.*, b: &int): *int -> b.*, slot.*.* = {
    slot.* = b;
    return *slot.*.*;
};
var x = 1;
var y = 2;
var w = &x;
val seen = hand(&w, &y);
val v = seen.*;
w.* = 5;
