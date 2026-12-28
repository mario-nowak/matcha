struct Point { x: i32, y: i32 }
struct Route<'a> { stops: Vec<&'a Point>, length: usize }

fn first<T: Copy>(values: &[T]) -> T {
    values[0]
}

fn total_x(path: &Route) -> i32 {
    let mut sum = 0;
    for stop in &path.stops {
        sum += stop.x;
    }
    sum
}

fn main() {
    let depot = Point { x: 0, y: 0 };
    let mut market = Point { x: 4, y: 3 };
    let harbor = Point { x: 9, y: 1 };
    let mut route = Route { stops: vec![&depot, &market], length: 2 };
    let planner = &route;
    let start = first(&route.stops);
    let distance = total_x(planner);
    route.stops.push(&harbor);
    route.length += 1;
    let reach = start.x + distance; // MARK: start
    route.length = reach as usize;
    let mut offset = 0;
    while offset < reach {
        offset += start.y;
    }
    market.y = offset;
}
