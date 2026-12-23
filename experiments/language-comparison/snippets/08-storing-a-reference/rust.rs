struct View<'a> { target: &'a i32 }

fn show(view: &mut View, value: &i32) {
    view.target = value;
}

fn main() {
    let (a, b) = (1, 2);
    let mut view = View { target: &a };
    show(&mut view, &b);
    println!("{}", view.target);
}
