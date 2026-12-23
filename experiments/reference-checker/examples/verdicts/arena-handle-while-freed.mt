// Rejected: the arena is freed while a reference to the arena itself is in use.
explicit frees;
val arena = Arena { used = 0 };
val r = *arena;
free(arena);
val c = create(*r.*, 1);

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
