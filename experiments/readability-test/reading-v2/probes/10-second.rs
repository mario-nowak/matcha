struct Point { x: i32, y: i32 }
struct Pin<'a> { spot: &'a Point, weight: i32 }
struct Board<'a, 'b> { active: &'a mut Pin<'b>, pinned: &'a Pin<'b> }

fn heavier(plan: &Board) -> i32 {
    let mut heaviest = plan.active.weight;
    if plan.pinned.weight > heaviest {
        heaviest = plan.pinned.weight;
    }
    heaviest
}

fn main() {
    let mut dock = Point { x: 1, y: 0 };
    let mill = Point { x: 6, y: 2 };
    let mut gate = Point { x: 3, y: 3 };
    let mut first = Pin { spot: &dock, weight: 1 };
    let mut second = Pin { spot: &mill, weight: 2 };
    let board = Board { active: &mut first, pinned: &second };
    let desk = &board;
    let anchor = desk.pinned.spot; // MARK: anchor
    second = Pin { spot: &gate, weight: 9 };
    println!("{}", anchor.x);
}
