// Rejected: the deferred `free` runs while a reference to the box is still in use.
explicit frees;
item keep[slotTarget](slot: &(*int -> slotTarget), b: *Box<int> -> slotTarget): unit = { slot.* = *b.*.*; };
var x = 1;
var seen = *x;
{
    val c = Box(1);
    defer free(c);
    keep(&seen, *c);
}
val v = seen.*;
