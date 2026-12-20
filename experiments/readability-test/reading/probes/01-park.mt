item Point = structure { x: int; y: int; };
item closer(target: *Point, first: *Point, second: *Point): *Point -> first.*, second.* = {
    if ? {
        return second;
    }
    return first;
};
var home = Point { x = 0, y = 0 };
val shop = Point { x = 3, y = 4 };
var park = Point { x = 1, y = 1 };
val nearest = closer(*home, *shop, *park); // MARK: nearest
park = Point { x = 9, y = 9 };
val probeUse = nearest.*.x;
