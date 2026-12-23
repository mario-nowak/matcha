// Rejected: the failing call frees `b` itself, but nobody frees `c`.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item give(^a: Box<int>): Box<int> ! = { errdefer free(a); val n = try may(); return a; };
item two(^p: Box<int>, ^q: Box<int>): unit = { free(p); free(q); };
item run(): unit ! = { val b = Box(1); val c = Box(2); val d = try give(^b); two(^d, ^c); };
try run();
