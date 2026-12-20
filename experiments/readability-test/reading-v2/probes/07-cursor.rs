struct Point { x: i32, y: i32 }
struct Editor<'a> { target: &'a mut Point, guide: &'a Point }

fn nudge(target: &mut Point, guide: &Point) {
    target.x += guide.x;
    target.y += guide.y;
}

fn snap(point: &mut Point, grid: i32) -> &mut i32 {
    if point.y % grid != 0 {
        point.y = grid;
    }
    &mut point.x
}

fn main() {
    let mut cursor = Point { x: 1, y: 1 };
    let mut ruler = Point { x: 2, y: 0 };
    let mut spare = Point { x: 0, y: 3 };
    let mut step = 4;
    let editor = Editor { target: &mut cursor, guide: &ruler };
    nudge(editor.target, editor.guide);
    let tip = snap(editor.target, step); // MARK: tip
    cursor = Point { x: 9, y: 9 };
    println!("{}", *tip);
}
