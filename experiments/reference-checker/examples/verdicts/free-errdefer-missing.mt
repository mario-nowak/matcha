// Rejected: the box is lost if the call fails.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item build(): Box<int> ! = { val b = Box(1); val n = try may(); return b; };
val made = try build();
free(made);
