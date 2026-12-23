item Point = structure { x: int; y: int; };
item Area = structure { low: Point; high: Point; };
item pick<T>(values: []T, scores: []int): *T -> values[_] = {
    var best = *values[0];
    for score in scores {
        if ? {
            best = *values[1];
        }
    }
    return best;
};
item corner(area: *Area, from: *Point, zoom: int): *Point -> area.* = {
    if ? {
        return *area.*.high;
    }
    return *area.*.low;
};
var north = Point { x = 0, y = 9 };
val south = Point { x = 0, y = 1 };
var zone = Area { low = Point { x = 0, y = 0 }, high = Point { x = 5, y = 5 } };
var weights = List(3, 7);
val targets = List(*north, *south);
var scale = 2;
val chosen = pick(items(targets), items(weights)); // MARK: chosen
append(weights, 5);
val aim = corner(*zone, chosen.*, scale);
scale = scale + aim.*.x;
zone.high.y = scale;
north.x = zone.high.y;
val reach = chosen.*.*.y + scale;
