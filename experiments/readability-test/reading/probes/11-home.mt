item Point = structure { x: int; y: int; };
item Shape = union { Circle: int, Spot: *Point };
item anchorOf(shape: *Shape, fallback: *Point): *Point -> shape.*.Spot.*, fallback.* = {
    match shape.* {
        Circle(radius) => {
        }
        Spot(spot) => {
            return spot.*;
        }
    }
    return fallback;
};
var home = Point { x = 1, y = 2 };
var park = Point { x = 7, y = 7 };
var marker = Shape.Spot(*home);
val anchor = anchorOf(*marker, *park); // MARK: anchor
home = Point { x = 9, y = 9 };
val probeUse = anchor.*.x;
