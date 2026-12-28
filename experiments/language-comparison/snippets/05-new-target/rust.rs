struct View<'a> { target: &'a i32 }

fn main() {
    let mut a = 1;
    let b = 2;
    let mut view = View { target: &a };
    let before = *view.target;
    view.target = &b;
    a = 5;
    let after = *view.target;
    println!("{before} {after} {a}");
}
