// Rejected: a `return` leaves the loop, and nobody frees the elements that are left.
explicit frees;
item firstOnly(^list: List<Box<int>>): unit = {
    for b in drain(list) {
        free(b);
        if ? { return; }
    }
};
val boxes = List(Box(1), Box(2));
firstOnly(^boxes);
