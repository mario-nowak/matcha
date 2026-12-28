struct Point { x: i32, y: i32 }

fn closer<'a>(target: &Point, first: &'a Point, second: &'a Point) -> &'a Point {
    let distance = |point: &Point| (point.x - target.x).abs() + (point.y - target.y).abs();
    if distance(second) < distance(first) { second } else { first }
}

fn main() {
    let mut home = Point { x: 0, y: 0 };
    let shop = Point { x: 3, y: 4 };
    let park = Point { x: 1, y: 1 };
    let nearest = closer(&home, &shop, &park); // MARK: nearest
    home.x = 2;
    let total = nearest.x + home.x;
    println!("{total}");
}
