pub fn call_twice(action: &mut impl FnMut(i32)) {
    action(1);
    action(2);
}

pub fn add_twice(counter: &mut i32) {
    let mut bump = |amount: i32| *counter += amount;
    call_twice(&mut bump);
}

pub fn latest<'a>(getter: &impl Fn() -> &'a i32) -> &'a i32 {
    let _ignored = getter();
    getter()
}

fn main() {
    let mut count = 10;
    add_twice(&mut count);
    let reader = || &count;
    let seen = latest(&reader);
    let value = *seen;
    count = 0;
    println!("{value} {count}");
}
