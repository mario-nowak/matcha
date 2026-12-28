pub fn keep_if_above<'a>(kept: &mut Vec<&'a mut i32>, value: &'a mut i32, limit: &i32) {
    if *value > *limit {
        kept.push(value);
    }
}

fn main() {
    let mut low = 1;
    let mut high = 5;
    let mut threshold = 3;
    let mut targets: Vec<&mut i32> = vec![&mut low];
    keep_if_above(&mut targets, &mut high, &threshold);
    threshold = 10;
    for target in targets.iter_mut() {
        **target += 1;
    }
    let total = low + high;
    println!("{total} {threshold}");
}
