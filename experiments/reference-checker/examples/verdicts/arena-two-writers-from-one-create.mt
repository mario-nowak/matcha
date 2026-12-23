// Accepted: one `create` in a loop makes a new cell each time, so both writers have a cell of their own.
val arena = Arena { used = 0 };
var zero = 0;
var previous = &zero;
while ? {
    val current = createMutable(*arena, 1);
    previous.* = current.*;
    previous = current;
}

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
