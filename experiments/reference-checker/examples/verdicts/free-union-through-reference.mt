// Rejected: the assignment through the reference drops the box in the union.
explicit frees;
item Slot = moving union { Count: int, Boxed: Box<int> };
var slot = Slot.Boxed(Box(1));
val s = &slot;
s.* = Slot.Count(1);
free(slot);
