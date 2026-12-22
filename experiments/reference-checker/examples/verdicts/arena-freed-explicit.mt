// Rejected: the arena is freed while a cell is in use.
explicit frees;
val arena = Arena();
val cell = create(arena, 5);
free(arena);
val v = cell.*;
