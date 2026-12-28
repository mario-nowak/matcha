// Accepted: a cursor walks down a tree, and the tree is free again after the last use of the cursor.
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
cursor.* = Tree.Leaf(3);
root = Tree.Leaf(4);
