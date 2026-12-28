use bumpalo::Bump;

fn main() {
    let arena = Bump::new();
    let first = arena.alloc(1);
    let second = arena.alloc(2);
    *first = *second;
    *second = 5;
    println!("{first} {second}");
}
