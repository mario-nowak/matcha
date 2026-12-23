var arena = Arena.empty(allocator);
val node = try arena.create(5);
free(^arena);
val copy = node.*;
