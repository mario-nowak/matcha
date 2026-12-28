// Accepted: the left and the right side can be borrowed at the same time.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
var root = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));
match &root {
    Leaf(leaf) => { }
    Branch(fork) => {
        val left = &fork.*.*.left;
        val right = &fork.*.*.right;
        left.* = Tree.Leaf(3);
        val old = replace(&left.*, Tree.Leaf(5));
        right.* = old;
    }
}
