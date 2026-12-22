// Rejected: the error leaves the loop, and nobody frees the elements that are left.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item all(^list: List<Box<int>>): unit ! = { for b in drain(list) { free(b); val n = try may(); } };
val boxes = List(Box(1), Box(2));
try all(^boxes);
