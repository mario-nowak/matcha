item Point = structure { x: int; y: int; };
item Body = structure { position: Point; velocity: Point; };
item steer(body: &Body, goal: *Point, limit: int): &Point -> body.*.velocity = {
    if ? {
        body.*.velocity.x = goal.*.x + body.*.position.x;
    }
    if ? {
        body.*.velocity.y = limit;
    }
    return &body.*.velocity;
};
item advance(craft: &Body): unit = {
    craft.*.position.x = craft.*.position.x + craft.*.velocity.x;
    craft.*.position.y = craft.*.position.y + craft.*.velocity.y;
};
var ship = Body { position = Point { x = 0, y = 0 }, velocity = Point { x = 1, y = 1 } };
var beacon = Point { x = 9, y = 4 };
var cap = 3;
val pilot = &ship;
advance(&pilot.*);
val push = steer(&pilot.*, *beacon, cap); // MARK: push
beacon.x = 2;
cap = cap + 1;
push.*.x = push.*.x + cap;
push.*.y = push.*.y + beacon.y;
advance(pilot);
val speed = ship.velocity.x + ship.velocity.y;
