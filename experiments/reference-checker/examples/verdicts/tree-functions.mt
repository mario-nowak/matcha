// Accepted: insert, sum, and a walk to the leftmost leaf.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item insert(tree: &Tree, value: int): unit = {
    match &tree.* {
        Leaf(leaf) => { leaf.* = value; }
        Branch(fork) => {
            if ? {
                insert(&fork.*.*.left, value);
            } else {
                insert(&fork.*.*.right, value);
            }
        }
    }
};
item sum(tree2: *Tree): int = {
    var total = 0;
    match tree2.* {
        Leaf(leaf2) => { total = leaf2.*; }
        Branch(fork2) => { total = sum(*fork2.*.*.left) + sum(*fork2.*.*.right); }
    }
    return total;
};
item leftmost(tree3: &Tree): &Tree -> tree3.* = {
    var cursor = &tree3.*;
    while ? {
        match &cursor.* {
            Leaf(leaf3) => { }
            Branch(fork3) => { cursor = &fork3.*.*.left; }
        }
    }
    return cursor;
};
var root = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));
insert(&root, 5);
val low = leftmost(&root);
low.* = Tree.Leaf(6);
val total2 = sum(*root);
