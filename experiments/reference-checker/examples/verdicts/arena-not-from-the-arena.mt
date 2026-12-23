// Strict: the function hands back a cell that it was given. The arrow of the arena covers only cells that it makes.
item Point = structure { x: int; y: int; };
item pick(cells: *Arena, given: &Point): &Point -> cells.* = { return given; };
val arena = Arena { used = 0 };
val first = createMutable(*arena, Point { x = 1, y = 2 });
val second = pick(*arena, &first.*);

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
