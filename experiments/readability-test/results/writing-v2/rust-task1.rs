fn find_or_append(list: &mut Vec<i32>, limit: i32, value: i32) -> &mut i32 {
    if let Some(index) = list.iter().position(|&element| element > limit) {
        return &mut list[index];
    }
    list.push(value);
    list.last_mut().unwrap()
}

fn main() {
    let mut list = vec![1, 5, 9];
    let first = find_or_append(&mut list, 4, 20);
    *first += 100;
    let second = find_or_append(&mut list, 200, 7);
    *second += 1;
    list.push(30);
    for element in &list {
        println!("{}", element);
    }
}
