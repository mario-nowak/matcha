pub struct Point {
    pub x: i32,
    pub y: i32,
}

pub struct Corners<'a> {
    pub low: &'a Point,
    pub high: &'a Point,
}

pub fn corners_of(points: &[Point]) -> Corners<'_> {
    Corners { low: &points[0], high: &points[1] }
}

pub fn sum_x(corners: &Corners) -> i32 {
    corners.low.x + corners.high.x
}

fn main() {
    let mut points = vec![Point { x: 1, y: 0 }, Point { x: 2, y: 0 }];
    let corners = corners_of(&points);
    let before = sum_x(&corners);
    points.push(Point { x: 10, y: 0 });
    points[0].x = 4;
    let grown = corners_of(&points);
    let after = sum_x(&grown);
    println!("{before} {after}");
}
