// Rejected: if the second argument fails, nobody frees the first one.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item two(^a: Box<int>, n: int): unit = { free(a); };
item run(): unit ! = { val b = Box(1); two(^b, try may()); };
try run();
