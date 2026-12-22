// Rejected: `T` is a tree of write references.
item Tree = moving union { Leaf: &int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item pass<T>(^given: T): T -> given.* = { return given; };
var a = 1;
var b = 2;
val root = Tree.Branch(Box(Fork { left = Tree.Leaf(&a), right = Tree.Leaf(&b) }));
var same = pass(^root);
b = 3;
match &same {
    Leaf(leaf) => { leaf.*.* = 1; }
    Branch(fork) => {
        match &fork.*.*.right {
            Leaf(leaf2) => { leaf2.*.* = 1; }
            Branch(deep) => { }
        }
    }
}
