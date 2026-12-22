// Strict: `rightOf` returns the right subtree. The caller takes it for some subtree, so it may also be the left one.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
val right = rightOf(*pair);
pair.left = Tree.Leaf(0);
val seen = right;
