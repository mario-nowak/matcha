fn call_twice<F: FnMut(i32) + ?Sized>(callback: &mut F) {
    callback(1);
    callback(2);
}

fn add_twice(counter: &mut i32) {
    let mut add = |amount: i32| *counter += amount;
    call_twice(&mut add);
}

fn latest<'a, F: Fn() -> &'a i32 + ?Sized>(get: &F) -> &'a i32 {
    get();
    get()
}

fn main() {
    let mut counter = 10;
    add_twice(&mut counter);
    let get_counter = || &counter;
    let read = *latest(&get_counter);
    counter = 0;
    println!("{} {}", read, counter);
}
