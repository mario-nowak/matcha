// Rejected: `b` was moved into a call that never happens, because its other argument fails.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item one(^a: Box<int>, n: int): Box<int> = { return a; };
var b = Box(1);
val old = one(^b, try may());
free(old);
