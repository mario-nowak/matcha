fn pick<'a>(left: &'a i32, right: &'a i32) -> &'a i32 {
    if left < right { left } else { right }
}

fn main() {
    let a = 1;
    let mut b = 2;
    let chosen = pick(&a, &b);
    b = 5;
    let copy = *chosen;
    println!("{copy} {b}");
}
