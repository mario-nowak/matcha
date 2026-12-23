// Rejected: `T` is a tree of write references.
item Tree[place] = moving union { Leaf: &int -> place, Branch: Box<Fork[place]> };
item Fork[place] = moving structure { left: Tree[place]; right: Tree[place]; };
item pass<T>(^given: T): T = { return given; };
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
