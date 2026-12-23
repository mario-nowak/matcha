// Rejected: `errdefer` frees the box only on an error. At the normal end, nobody does.
explicit frees;
item run(): unit ! = {
    val b = Box(1);
    errdefer free(b);
    if ? { fail; }
};
try run();
