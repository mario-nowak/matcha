// Accepted: the call that may fail comes before anything that needs a free.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
val pair = List(try mayBox(), Box(2));
for b in drain(pair) { free(b); }
