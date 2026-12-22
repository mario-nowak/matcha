// Rejected: the arena is freed while a reference to the arena itself is in use.
explicit frees;
val arena = Arena();
val r = *arena;
free(arena);
val c = create(r.*, 1);
