// Rejected: in the second round, `previous` is an older cell from the same `create`, and it reads `y`.
item Link = structure { target: *int; };
val arena = Arena();
var x = 1;
var y = 2;
var previous = createMutable(arena, Link { target = *x });
while ? {
    val current = createMutable(arena, Link { target = *x });
    y = 5;
    val v = previous.*.target.*;
    current.*.target = *y;
    previous = current;
}
