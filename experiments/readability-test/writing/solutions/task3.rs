#[derive(Clone, Copy)]
pub struct Node<'a> {
    pub left: &'a i32,
    pub right: &'a i32,
}

#[derive(Clone, Copy)]
pub struct Tree<'a> {
    pub value: i32,
    pub left: &'a Node<'a>,
    pub right: &'a Node<'a>,
}

pub fn build_tree(arena: &Arena) -> &mut Tree<'_> {
    let one = arena.alloc(1);
    let two = arena.alloc(2);
    let three = arena.alloc(3);
    let four = arena.alloc(4);
    let lower = arena.alloc(Node { left: one, right: two });
    let upper = arena.alloc(Node { left: three, right: four });
    arena.alloc(Tree { value: 0, left: lower, right: upper })
}

pub fn sum_tree(tree: &Tree) -> i32 {
    let leaves = tree.left.left + tree.left.right + tree.right.left + tree.right.right;
    tree.value + leaves
}

fn main() {
    let arena = Arena::new();
    let first = build_tree(&arena);
    let second = build_tree(&arena);
    first.value = 5;
    let sum = sum_tree(first) + sum_tree(second);
    println!("{sum}");
}
