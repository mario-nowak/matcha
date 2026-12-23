enum Tree { Leaf(i32), Branch(Box<Fork>) }
struct Fork { left: Tree, right: Tree }

fn right_of(fork: &Fork) -> &Tree {
    &fork.right
}

fn count_leaves(tree: &Tree) -> i32 {
    match tree {
        Tree::Leaf(_) => 1,
        Tree::Branch(fork) => count_leaves(&fork.left) + count_leaves(&fork.right),
    }
}

fn main() {
    let mut pair = Fork { left: Tree::Leaf(1), right: Tree::Leaf(2) };
    let right = right_of(&pair);
    pair.left = Tree::Leaf(0);
    let count = count_leaves(right);
    println!("{count} {}", count_leaves(&pair.left));
}
