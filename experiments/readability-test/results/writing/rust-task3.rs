#[derive(Clone, Copy)]
struct Node<'a> {
    left: &'a i32,
    right: &'a i32,
}

#[derive(Clone, Copy)]
struct Tree<'a> {
    value: i32,
    left: &'a Node<'a>,
    right: &'a Node<'a>,
}

fn build_tree<'a>(arena: &'a Arena) -> &'a mut Tree<'a> {
    let one: &'a i32 = arena.alloc(1);
    let two: &'a i32 = arena.alloc(2);
    let three: &'a i32 = arena.alloc(3);
    let four: &'a i32 = arena.alloc(4);
    let left: &'a Node<'a> = arena.alloc(Node { left: one, right: two });
    let right: &'a Node<'a> = arena.alloc(Node { left: three, right: four });
    arena.alloc(Tree { value: 0, left, right })
}

fn sum_tree(tree: &Tree) -> i32 {
    tree.value + *tree.left.left + *tree.left.right + *tree.right.left + *tree.right.right
}

fn main() {
    let arena = Arena::new();
    let first = build_tree(&arena);
    let second = build_tree(&arena);
    first.value = 5;
    let first_sum = sum_tree(first);
    let second_sum = sum_tree(second);
    println!("{first_sum} {second_sum}");
}
