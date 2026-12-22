// Rejected: a closure made the cell, and the arena ends.
var x = 1;
var seen = *x;
{
    val arena = Arena();
    val make = () => { return create(arena, 5); };
    seen = make();
}
val v = seen.*;
