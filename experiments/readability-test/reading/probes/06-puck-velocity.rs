struct Point { x: i32, y: i32 }
struct Body { position: Point, velocity: Point }
struct Mover<'a> { target: &'a mut Point, step: &'a Point }

fn main() {
    let mut ball = Body { position: Point { x: 0, y: 0 }, velocity: Point { x: 2, y: 3 } };
    let mut puck = Body { position: Point { x: 5, y: 5 }, velocity: Point { x: 1, y: 0 } };
    let mut mover = Mover { target: &mut puck.position, step: &ball.velocity };
    if puck.velocity.x > ball.velocity.x {
        mover.step = &puck.velocity;
    }
    mover.target.x += mover.step.x; // MARK: mover.step
    puck.velocity = Point { x: 9, y: 9 };
    println!("{}", mover.step.x);
}
