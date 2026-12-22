// Rejected: the box is already inside a half-finished value when the call fails.
explicit frees;
item may(): int ! = { if ? { fail; } return 1; };
item mayBox(): Box<int> ! = { if ? { fail; } return Box(1); };
item Pair = moving structure { f: Box<int>; n: int; };
item Slot = moving union { Count: int, Both: Pair };
val slot = Slot.Both(Pair { f = Box(1), n = try may() });
free(slot);
