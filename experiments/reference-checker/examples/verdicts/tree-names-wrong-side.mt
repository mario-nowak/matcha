// Rejected: `deep` may return a part of the left side, and the result names only the right one.
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
item rightOf(fork: *Fork): *Tree -> fork.*.right = { return *fork.*.right; };
item deep(f3: *Fork): *Tree -> f3.*.right = { match f3.*.left { Leaf(l) => { } Branch(b) => { return *b.*.*.right; } } return *f3.*.right; };
var pair = Fork { left = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(3) })), right = Tree.Leaf(2) };
val some = deep(*pair);
pair.left = Tree.Leaf(0);
val seen = *some.*;
val last = replace(&pair.right, Tree.Leaf(5));
match seen.* { Leaf(l2) => { } Branch(b2) => { } }
