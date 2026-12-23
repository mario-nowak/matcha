struct Node<'n, 'c> { name: &'n i32, comment: &'c i32, next: Option<Box<Node<'n, 'c>>> }

fn rename<'n>(node: &mut Node<'n, '_>, text: &'n i32) {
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
    println!("{}", first.name);
    let comment = first.comment;
    fresh = 3;
    let copy = *comment;
    println!("{copy} {fresh}");
}
