item Point = structure { x: int; y: int; };
item Route = moving structure { stops: List<*Point>; length: int; };
item first<T: Copyable>(values: []T): T -> values[_].* = {
    return values[0];
};
item totalX(path: *Route): int = {
    var sum = 0;
    for stop in items(path.*.stops) {
        sum = sum + stop.*.*.x;
    }
    return sum;
};
val depot = Point { x = 0, y = 0 };
var market = Point { x = 4, y = 3 };
val harbor = Point { x = 9, y = 1 };
var route = Route { stops = List(*depot, *market), length = 2 };
val planner = *route;
val start = first(items(route.stops));
val distance = totalX(planner);
append(route.stops, *harbor);
route.length = route.length + 1;
val reach = start.*.x + distance; // MARK: start
route.length = reach;
var offset = 0;
while ? {
    offset = offset + start.*.y;
}
market.y = offset;
