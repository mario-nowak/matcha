fn main() {
    let mut total = 1;
    let reader = &total;
    let copy = *reader;
    total = 5;
    println!("{copy} {total}");
}
