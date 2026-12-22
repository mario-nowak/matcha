// Accepted: one `create` in a loop makes a new cell each time, so both writers have a cell of their own.
val arena = Arena();
var zero = 0;
var previous = &zero;
while ? {
    val current = createMutable(arena, 1);
    previous.* = current.*;
    previous = current;
}
