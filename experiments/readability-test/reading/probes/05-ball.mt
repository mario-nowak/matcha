item Point = structure { x: int; y: int; };
item Body = structure { position: Point; velocity: Point; };
item Mover = moving structure { target: &Point; step: *Point; };
item advance(motion: &Mover): unit = {
    motion.*.target.*.x = motion.*.target.*.x + motion.*.step.*.x;
    motion.*.target.*.y = motion.*.target.*.y + motion.*.step.*.y;
};
var ball = Body { position = Point { x = 0, y = 0 }, velocity = Point { x = 2, y = 3 } };
var mover = Mover { target = &ball.position, step = *ball.velocity }; // MARK: mover.step
ball = Body { position = Point { x = 1, y = 1 }, velocity = Point { x = 1, y = 1 } };
val probeUse = mover.step.*.x;
