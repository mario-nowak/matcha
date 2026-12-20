struct Point { x: i32, y: i32 }
struct Body { position: Point, velocity: Point }
struct Mover<'a> { target: &'a mut Point, step: &'a Point }

fn advance(mover: &mut Mover<'_>) {
    mover.target.x += mover.step.x;
    mover.target.y += mover.step.y;
}

fn main() {
    let mut ball = Body { position: Point { x: 0, y: 0 }, velocity: Point { x: 2, y: 3 } };
    let mut mover = Mover { target: &mut ball.position, step: &ball.velocity }; // MARK: mover.step
    ball = Body { position: Point { x: 1, y: 1 }, velocity: Point { x: 1, y: 1 } };
    println!("{}", mover.step.x);
}
