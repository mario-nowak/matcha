// Accepted: the loop frees the list itself, and numbers need no free.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item all(^list: List<int>): unit ! = { for b in drain(list) { val n = try may(); } };
val numbers = List(1, 2);
try all(^numbers);
