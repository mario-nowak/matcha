// Rejected: the write changes the side that `right` points to.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
val right = rightOf(*pair);
pair.right = Tree.Leaf(0);
val seen = right.*;
