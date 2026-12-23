// Rejected: a function puts a second reference to the left leaf into the right side.
item Tree[place] = moving union { Leaf: &int -> place, Branch: Box<Fork[place]> };
item Fork[place] = moving structure { left: Tree[place]; right: Tree[place]; };
item share(tree: &Tree): unit = {
    match &tree.* {
        Leaf(leaf) => { }
        Branch(fork) => {
            match &fork.*.*.left {
                Leaf(first) => { fork.*.*.right = Tree.Leaf(&first.*.*); }
                Branch(deeper) => { }
            }
        }
    }
};
var a = 1;
var b = 2;
var root = Tree.Branch(Box(Fork { left = Tree.Leaf(&a), right = Tree.Leaf(&b) }));
share(&root);
match &root {
    Leaf(leaf2) => { }
    Branch(fork2) => {
        match &fork2.*.*.left {
            Leaf(l1) => {
                match &fork2.*.*.right {
                    Leaf(l2) => {
                        l1.*.* = 5;
                        l2.*.* = 6;
                    }
                    Branch(x1) => { }
                }
            }
            Branch(x2) => { }
        }
    }
}
