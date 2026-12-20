struct Point { x: i32, y: i32 }

fn remember_if_far<'a>(seen: &mut Vec<&'a Point>, point: &'a Point, limit: &Point) {
    if point.x + point.y > limit.x + limit.y {
        seen.push(point);
    }
}

fn main() {
    let home = Point { x: 0, y: 0 };
    let mut office = Point { x: 8, y: 6 };
    let mut cafe = Point { x: 2, y: 1 };
    let mut visited = vec![&home];
    remember_if_far(&mut visited, &office, &cafe);
    cafe.x = 9;
    let newest = visited[1]; // MARK: newest
    office = Point { x: 9, y: 9 };
    println!("{}", newest.x);
}
