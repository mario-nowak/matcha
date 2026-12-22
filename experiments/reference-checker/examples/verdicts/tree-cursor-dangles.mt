// Rejected: the tree is replaced while the cursor is still in use.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
var root = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));
var cursor = &root;
while ? {
    match &cursor.* {
        Leaf(leaf) => { }
        Branch(fork) => { cursor = &fork.*.*.left; }
    }
}
root = Tree.Leaf(4);
cursor.* = Tree.Leaf(5);
