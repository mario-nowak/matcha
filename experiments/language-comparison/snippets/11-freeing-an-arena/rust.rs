use bumpalo::Bump;

fn main() {
    let arena = Bump::new();
    let node = arena.alloc(5);
    drop(arena);
    let copy = *node;
    println!("{copy}");
}
