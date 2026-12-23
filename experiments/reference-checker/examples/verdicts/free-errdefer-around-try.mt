// Accepted: `b` is still in its name when the call fails, so the `errdefer` frees it.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item two(n: int, ^a: Box<int>): unit = { free(a); };
item run(): unit ! = { val b = Box(1); errdefer free(b); two(try may(), ^b); };
try run();
