// Rejected: `writeRight` gets the whole pair while a write reference to its left side is on its way to the call.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
item writeLeft(g: &Fork): &Tree -> g.*.left = { return &g.*.left; };
item writeRight(h: &Fork): &Tree -> h.*.right = { return &h.*.right; };
item clear(t1: &Tree, t2: &Tree): unit = { t1.* = Tree.Leaf(0); t2.* = Tree.Leaf(0); };
var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
clear(&pair.left, writeRight(&pair));
