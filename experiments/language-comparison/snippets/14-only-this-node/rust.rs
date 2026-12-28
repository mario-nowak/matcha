struct Node<'t> { name: &'t i32, next: Option<Box<Node<'t>>> }

fn set_name<'t>(node: &mut Node<'t>, text: &'t i32) {
    node.name = text;
}

fn next_name<'t>(node: &Node<'t>, fallback: &'t i32) -> &'t i32 {
    match &node.next {
        None => fallback,
        Some(next) => next.name,
    }
}

fn main() {
    let old = 1;
    let mut fresh = 2;
    let second = Node { name: &old, next: None };
    let mut first = Node { name: &old, next: Some(Box::new(second)) };
    set_name(&mut first, &fresh);
    let name = next_name(&first, &old);
    fresh = 3;
    let copy = *name;
    println!("{copy} {fresh}");
}
