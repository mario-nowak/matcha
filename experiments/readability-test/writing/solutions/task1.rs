pub fn first_of_longer<'a>(first: &'a [i32], second: &'a [i32]) -> &'a i32 {
    if first.len() >= second.len() {
        &first[0]
    } else {
        &second[0]
    }
}

fn main() {
    let mut first = vec![1, 2, 3];
    let mut second = vec![4, 5];
    let chosen = first_of_longer(&first, &second);
    let value = *chosen;
    first.push(6);
    second.push(7);
    println!("{value}");
}
