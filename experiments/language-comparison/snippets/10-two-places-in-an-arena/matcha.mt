var arena = Arena.empty(allocator);
defer free(^arena);
val first = try arena.createMutable(1);
val second = try arena.createMutable(2);
first.* = second.*;
second.* = 5;
