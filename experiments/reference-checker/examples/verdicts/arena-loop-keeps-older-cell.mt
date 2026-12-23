// Rejected: in the second round, `previous` is an older cell from the same `create`, and it reads `y`.
item Link[place] = structure { target: *int -> place; };
val arena = Arena { used = 0 };
var x = 1;
var y = 2;
var previous = createMutable(*arena, Link { target = *x });
while ? {
    val current = createMutable(*arena, Link { target = *x });
    y = 5;
    val v = previous.*.target.*;
    current.*.target = *y;
    previous = current;
}

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
