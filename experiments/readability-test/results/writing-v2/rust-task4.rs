fn keep_if_above<'a>(list: &mut Vec<&'a mut i32>, value: &'a mut i32, limit: &i32) {
    if *value > *limit {
        list.push(value);
    }
}

fn main() {
    let mut low = 1;
    let mut high = 5;
    let mut threshold = 3;
    let mut list = vec![&mut low];
    keep_if_above(&mut list, &mut high, &threshold);
    threshold = 10;
    for element in list.iter_mut() {
        **element += 1;
    }
    let sum = low + high;
    println!("{} {}", sum, threshold);
}
