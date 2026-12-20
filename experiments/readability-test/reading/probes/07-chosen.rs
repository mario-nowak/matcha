struct Point { x: i32, y: i32 }
struct Selection<'a> { target: &'a Point }

fn select_if_higher<'a>(selection: &mut Selection<'a>, point: &'a Point) {
    if point.y > selection.target.y {
        selection.target = point;
    }
}

fn main() {
    let left = Point { x: 1, y: 1 };
    let mut middle = Point { x: 2, y: 5 };
    let right = Point { x: 3, y: 2 };
    let mut chosen = Selection { target: &left };
    select_if_higher(&mut chosen, &middle);
    select_if_higher(&mut chosen, &right);
    let picked = chosen.target; // MARK: picked
    chosen = Selection { target: &left };
    println!("{}", picked.y);
}
