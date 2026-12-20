item Point = structure { x: int; y: int; };
item Body = structure { position: Point; velocity: Point; };
item Mover = moving structure { target: &Point; step: *Point; };
var ball = Body { position = Point { x = 0, y = 0 }, velocity = Point { x = 2, y = 3 } };
var puck = Body { position = Point { x = 5, y = 5 }, velocity = Point { x = 1, y = 0 } };
var mover = Mover { target = &puck.position, step = *ball.velocity };
if ? {
    mover.step = *puck.velocity;
}
mover.target.*.x = mover.target.*.x + mover.step.*.x; // MARK: mover.step
ball.velocity.y = 0;
mover.target.*.y = mover.target.*.y + mover.step.*.y;
