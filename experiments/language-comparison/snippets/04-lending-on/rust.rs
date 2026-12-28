fn main() {
    let mut x = 1;
    let first = &mut x;
    let second = &mut *first;
    *first = 2;
    *second = 3;
    println!("{x}");
}
