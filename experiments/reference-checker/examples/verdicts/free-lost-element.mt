// Rejected: if the second element fails, nobody frees the first one.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
val list = List(Box(1), try mayBox());
for b in drain(list) { free(b); }
