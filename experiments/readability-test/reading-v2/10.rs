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
    let load = heavier(desk);
    board.active.weight = load + anchor.x;
    board.active.spot = &gate;
    let drift = board.pinned.weight + board.active.spot.y;
    first.weight = drift;
    second.weight = anchor.y;
    let mut path = first.spot.x;
    while path < 10 {
        path += anchor.x;
    }
    dock.y = path;
    gate.x = second.weight;
}
