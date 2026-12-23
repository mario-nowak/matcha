struct Stock { count: i32, total: i32 }

fn main() {
    let mut depot = Stock { count: 1, total: 2 };
    let held = &mut depot.count;
    depot.total = 5;
    *held = 3;
    println!("{} {}", depot.count, depot.total);
}
