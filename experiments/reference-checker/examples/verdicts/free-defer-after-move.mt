// Rejected: the deferred `free` comes after the value was moved.
explicit frees;
item take(^b: Box<int>): unit = { free(b); };
val b2 = Box(1);
defer free(b2);
take(^b2);
