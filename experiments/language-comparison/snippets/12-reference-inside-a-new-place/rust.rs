use bumpalo::Bump;

struct Link<'v> { target: &'v i32 }

fn remember<'r, 'v>(arena: &'r Bump, value: &'v i32) -> &'r Link<'v> {
    arena.alloc(Link { target: value })
}

fn main() {
    let mut a = 1;
    let arena = Bump::new();
    let link = remember(&arena, &a);
    a = 5;
    let copy = *link.target;
    println!("{copy} {a}");
}
