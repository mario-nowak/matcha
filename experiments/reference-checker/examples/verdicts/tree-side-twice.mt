// Rejected: the left side is borrowed twice, once directly and once deeper down.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
var root = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));
match &root {
    Leaf(leaf) => { }
    Branch(fork) => {
        match &fork.*.*.left {
            Leaf(inner) => {
                fork.*.*.left = Tree.Leaf(3);
                inner.* = 4;
            }
            Branch(deeper) => { }
        }
    }
}
