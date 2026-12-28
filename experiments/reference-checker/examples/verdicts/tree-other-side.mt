// Accepted: `right` is `pair.right`, and the write changes only `pair.left`.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
val right = rightOf(*pair);
pair.left = Tree.Leaf(0);
val seen = right;
