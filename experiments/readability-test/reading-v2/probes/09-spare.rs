struct Stock { counts: Vec<i32>, total: i32 }

fn reserve(stock: &mut Stock, amount: i32) -> &mut i32 {
    stock.counts.push(amount);
    stock.total += amount;
    &mut stock.counts[0]
}

fn restock(shelf: &mut Stock, extra: i32) {
    for count in shelf.counts.iter_mut() {
        *count += extra;
    }
    shelf.total += extra;
}

fn main() {
    let mut depot = Stock { counts: vec![4, 2], total: 6 };
    let mut spare = Stock { counts: vec![1], total: 1 };
    let keeper = &mut depot;
    restock(keeper, 1);
    let held = reserve(keeper, 3); // MARK: held
    spare = Stock { counts: vec![9], total: 9 };
    println!("{}", *held);
}
