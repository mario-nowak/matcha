// Rejected: a closure that owns a box must be freed too.
explicit frees;
val b = Box(1);
val look = [^b] () => { return b.*; };
val v = look();
