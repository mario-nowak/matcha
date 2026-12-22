// Rejected: `&h` is allowed, but the box cannot be freed while `r` is in use.
explicit frees;
item Holder = structure { target: *int; };
val box = Box(1);
var h = Holder { target = *box.* };
val r = *h.target.*;
val g = &h;
free(box);
val v = r.*;
