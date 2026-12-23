// Accepted: the same inside a `match`.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));
match &tree { Leaf(l) => { } Branch(b) => { val right = rightOf(*b.*.*); b.*.*.left = Tree.Leaf(0); val seen = right; } }
