struct Point { x: i32, y: i32 }
struct Area { low: Point, high: Point }

fn pick<'a, T>(values: &'a [T], scores: &[i32]) -> &'a T {
    let mut best = &values[0];
    for (index, score) in scores.iter().enumerate() {
        if *score > scores[0] {
            best = &values[index];
        }
    }
    best
}

fn corner<'a>(area: &'a Area, from: &Point, zoom: i32) -> &'a Point {
    if from.x * zoom > area.high.x {
        return &area.high;
    }
    &area.low
}

fn main() {
    let mut north = Point { x: 0, y: 9 };
    let south = Point { x: 0, y: 1 };
    let mut zone = Area { low: Point { x: 0, y: 0 }, high: Point { x: 5, y: 5 } };
    let mut weights = vec![3, 7];
    let targets = vec![&north, &south];
    let mut scale = 2;
    let chosen = pick(&targets, &weights); // MARK: chosen
    weights.push(5);
    let aim = corner(&zone, chosen, scale);
    scale += aim.x;
    zone.high.y = scale;
    north.x = zone.high.y;
    let reach = chosen.y + scale;
    println!("{}", reach);
}
