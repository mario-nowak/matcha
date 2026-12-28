// Rejected: the result points at `b` through `slot`, and the signature does not name that way.
item hand[slotTarget](slot: &(&int -> slotTarget), b: &int -> slotTarget): *int -> b.* = {
    slot.* = b;
    return *slot.*.*;
};
var x = 1;
var y = 2;
var w = &x;
val seen = hand(&w, &y);
w.* = 5;
val v = seen.*;
