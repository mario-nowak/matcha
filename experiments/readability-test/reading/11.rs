struct Point { x: i32, y: i32 }
enum Shape<'a> { Circle(i32), Spot(&'a Point) }

fn anchor_of<'a>(shape: &Shape<'a>, fallback: &'a Point) -> &'a Point {
    match *shape {
        Shape::Circle(_) => fallback,
        Shape::Spot(spot) => spot,
    }
}

fn main() {
    let mut home = Point { x: 1, y: 2 };
    let park = Point { x: 7, y: 7 };
    let mut marker = Shape::Spot(&home);
    let anchor = anchor_of(&marker, &park); // MARK: anchor
    marker = Shape::Circle(3);
    home.x = 5;
    println!("{}", anchor.x);
}
