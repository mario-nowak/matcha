// Rejected: `seen` is behind a read reference of `outer`, but `inner` itself is changed.
item Inner = moving structure { count: int; };
item Outer[place] = moving structure { view: *Inner -> place; count: int; };
item bump(b: &Inner): unit = { b.*.count = b.*.count + 1; };
var inner = Inner { count = 0 };
var outer = Outer { view = *inner, count = 0 };
val seen = *outer.view.*.count;
outer.count = 1;
bump(&inner);
val v = seen.*;
