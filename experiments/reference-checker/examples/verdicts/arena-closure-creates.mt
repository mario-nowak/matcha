// Rejected: a closure made the cell, and the arena ends.
var x = 1;
var seen = *x;
{
    val arena = Arena { used = 0 };
    val make = () => { return create(*arena, 5); };
    seen = make();
}
val v = seen.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
