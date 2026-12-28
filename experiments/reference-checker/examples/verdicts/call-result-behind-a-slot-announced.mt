// Rejected: the signature names both ways, so the caller sees the conflict.
item hand[slotTarget](slot: &(&int -> slotTarget), b: &int -> slotTarget): *int -> b.*, slot.*.* = {
    slot.* = b;
    return *slot.*.*;
};
var x = 1;
var y = 2;
var w = &x;
val seen = hand(&w, &y);
w.* = 5;
val v = seen.*;
