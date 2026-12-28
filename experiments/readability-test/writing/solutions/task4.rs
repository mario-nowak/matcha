pub enum Counter<'a> {
    Own(i32),
    Shared(&'a mut i32),
}

pub fn bump(counter: &mut Counter) {
    match counter {
        Counter::Own(count) => *count += 1,
        Counter::Shared(target) => **target += 1,
    }
}

fn main() {
    let mut hits = 5;
    let mut shared = Counter::Shared(&mut hits);
    bump(&mut shared);
    bump(&mut shared);
    let shared_result = hits;
    let mut own = Counter::Own(1);
    bump(&mut own);
    let own_result = match own {
        Counter::Own(count) => count,
        Counter::Shared(_) => 0,
    };
    println!("{shared_result} {own_result}");
}
