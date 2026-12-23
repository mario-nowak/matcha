struct Point { x: i32, y: i32 }

fn main() {
    let low = Point { x: 1, y: 1 };
    let mut high = Point { x: 9, y: 9 };
    let mut origin = Point { x: 0, y: 0 };
    let mut total = 0;
    let mut bound = &low;
    if origin.y < high.y {
        bound = &high;
    }
    let clamp = |value: i32| {
        if value > bound.x {
            return bound.x;
        }
        value
    }; // MARK: clamp
    let mut add = |amount: i32| total += amount;
    add(clamp(5));
    add(clamp(origin.y));
    origin.x = clamp(origin.x + 3);
    add(origin.x);
    total += 1;
    let shift = |point: &mut Point| {
        point.x += total;
        point.y += clamp(point.y);
    };
    shift(&mut origin);
    bound = &origin;
    high.y = total;
    println!("{}", high.x + bound.y);
}
