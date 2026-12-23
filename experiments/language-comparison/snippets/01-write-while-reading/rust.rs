fn main() {
    let mut total = 1;
    let reader = &total;
    total = 5;
    let copy = *reader;
    println!("{copy} {total}");
}
