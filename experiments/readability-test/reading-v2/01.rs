struct Point { x: i32, y: i32 }
struct Body { position: Point, velocity: Point }

fn steer<'a>(body: &'a mut Body, goal: &Point, limit: i32) -> &'a mut Point {
    if goal.x > body.position.x {
        body.velocity.x = goal.x + body.position.x;
    }
    if body.velocity.y > limit {
        body.velocity.y = limit;
    }
    &mut body.velocity
}

fn advance(craft: &mut Body) {
    craft.position.x += craft.velocity.x;
    craft.position.y += craft.velocity.y;
}

fn main() {
    let mut ship = Body { position: Point { x: 0, y: 0 }, velocity: Point { x: 1, y: 1 } };
    let mut beacon = Point { x: 9, y: 4 };
    let mut cap = 3;
    let pilot = &mut ship;
    advance(pilot);
    let push = steer(pilot, &beacon, cap); // MARK: push
    beacon.x = 2;
    cap += 1;
    push.x += cap;
    push.y += beacon.y;
    advance(pilot);
    println!("{}", ship.velocity.x + ship.velocity.y);
}
