item Point = structure { x: int; y: int; };
item closer(target: *Point, first: *Point, second: *Point): *Point -> first.*, second.* = {
    if ? {
        return second;
    }
    return first;
};
var home = Point { x = 0, y = 0 };
val shop = Point { x = 3, y = 4 };
val park = Point { x = 1, y = 1 };
val nearest = closer(*home, *shop, *park); // MARK: nearest
home.x = 2;
val total = nearest.*.x + home.x;
