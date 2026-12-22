// Rejected: a value of `T` may own memory, so a generic function cannot drop it.
explicit frees;
item drop<T>(^given: T): unit = { };
val b = Box(1);
drop(^b);
