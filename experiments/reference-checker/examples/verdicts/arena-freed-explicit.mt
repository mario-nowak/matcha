// Rejected: the arena is freed while a cell is in use.
explicit frees;
val arena = Arena { used = 0 };
val cell = create(*arena, 5);
free(arena);
val v = cell.*;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
