fn first_of_longer<'a>(first: &'a [i32], second: &'a [i32]) -> &'a i32 {
    if second.len() > first.len() {
        &second[0]
    } else {
        &first[0]
    }
}

fn main() {
    let mut short_and_long = vec![1, 2, 3];
    let mut short = vec![4, 5];
    let result = first_of_longer(&short_and_long, &short);
    let value = *result;
    println!("{value}");
    short_and_long.push(6);
    short.push(7);
}
