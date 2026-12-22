// Rejected: the error leaves the loop before the `free`.
explicit frees;
while ? { val b = Box(1); if ? { fail; } free(b); }
