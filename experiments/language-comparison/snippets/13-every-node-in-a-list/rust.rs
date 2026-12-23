struct Node<'t> { name: &'t i32, comment: &'t i32, next: Option<Box<Node<'t>>> }

fn rename<'t>(node: &mut Node<'t>, text: &'t i32) {
    node.name = text;
    if let Some(next) = &mut node.next {
        rename(next, text);
    }
}

fn main() {
    let old = 1;
    let mut fresh = 2;
    let second = Node { name: &old, comment: &old, next: None };
    let mut first = Node { name: &old, comment: &old, next: Some(Box::new(second)) };
    rename(&mut first, &fresh);
    let comment = first.comment;
    fresh = 3;
    let copy = *comment;
    println!("{copy} {fresh}");
}
