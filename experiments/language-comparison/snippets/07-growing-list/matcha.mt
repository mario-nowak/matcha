var numbers = try List.from([1, 2], allocator);
val first = *numbers.items()[0];
try numbers.append(3);
val copy = first.*;
free(^numbers);
