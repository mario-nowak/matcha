struct Stock { count: i32, total: i32 }

fn count_of(stock: &mut Stock) -> &mut i32 {
    &mut stock.count
}

fn main() {
    let mut depot = Stock { count: 1, total: 2 };
    let held = count_of(&mut depot);
    depot.total = 5;
    *held = 3;
    println!("{} {}", depot.count, depot.total);
}
