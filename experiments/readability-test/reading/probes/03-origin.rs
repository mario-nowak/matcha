struct Point { x: i32, y: i32 }
struct Ends<'a> { first: &'a Point, last: &'a Point }

fn ends_of<'a>(points: &'a [Point], fallback: &'a Point) -> Ends<'a> {
    Ends { first: &points[0], last: points.get(1).unwrap_or(fallback) }
}

fn main() {
    let mut stops = vec![Point { x: 1, y: 1 }, Point { x: 2, y: 2 }];
    let mut origin = Point { x: 0, y: 0 };
    let bounds = ends_of(&stops, &origin); // MARK: bounds.first
    origin = Point { x: 9, y: 9 };
    println!("{}", bounds.first.x);
}
