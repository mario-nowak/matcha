item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };

item rightOf(fork: *Fork): *Tree -> fork.*.right = *fork.*.right;

item countLeaves(tree: *Tree): int = match tree.* {
    Leaf(_) => 1,
    Branch(fork) => countLeaves(*fork.*.get().*.left) + countLeaves(*fork.*.get().*.right),
};

var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
defer free(^pair);
val right = rightOf(*pair);
free(^replace(&pair.left, Tree.Leaf(0)));
val count = countLeaves(right);
