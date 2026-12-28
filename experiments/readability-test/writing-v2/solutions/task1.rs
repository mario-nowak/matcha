// The natural code, a loop over `iter_mut()` that returns the match early, is rejected with E0499.
// This solution finds the index first, so no borrow of the list lives on the path that appends.
pub fn find_or_append(values: &mut Vec<i32>, limit: i32, fresh: i32) -> &mut i32 {
    if let Some(index) = values.iter().position(|value| *value > limit) {
        return &mut values[index];
    }
    values.push(fresh);
    values.last_mut().unwrap()
}

fn main() {
    let mut numbers = vec![1, 5, 9];
    let found = find_or_append(&mut numbers, 4, 20);
    *found += 100;
    let added = find_or_append(&mut numbers, 200, 7);
    *added += 1;
    numbers.push(30);
    println!("{numbers:?}");
}
