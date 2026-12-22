// Rejected: the result points into the closure that is freed.
explicit frees;
val b = Box(1);
val look = [^b] () => { return *b.*; };
val seen = look();
free(look);
val v = seen.*;
