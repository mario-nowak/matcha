struct Point { x: i32, y: i32 }
struct Line { start: Point, end: Point }

fn end_or<'a>(line: &'a Line, fallback: &'a Point) -> &'a Point {
    if line.end.x == line.start.x && line.end.y == line.start.y { fallback } else { &line.end }
}

fn main() {
    let mut road = Line { start: Point { x: 0, y: 0 }, end: Point { x: 5, y: 5 } };
    let mut origin = Point { x: 0, y: 0 };
    let target = end_or(&road, &origin); // MARK: target
    road = Line { start: Point { x: 1, y: 1 }, end: Point { x: 2, y: 2 } };
    println!("{}", target.x);
}
