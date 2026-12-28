// Strict: the active case owns nothing. The checker only looks at the type of the union.
explicit frees;
item Slot = moving union { Count: int, Boxed: Box<int> };
item read(^slot: Slot): int = {
    match slot { Count(n) => { return n.*; } Boxed(b) => { val v = b.*.*; } }
    free(slot);
    return 0;
};
val s2 = Slot.Count(1);
val v2 = read(^s2);
