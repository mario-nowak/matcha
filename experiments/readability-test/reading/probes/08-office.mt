item Point = structure { x: int; y: int; };
item rememberIfFar(seen: &List<*Point> -> point.*, point: *Point, limit: *Point): unit = {
    if ? {
        append(seen.*, point);
    }
};
val home = Point { x = 0, y = 0 };
var office = Point { x = 8, y = 6 };
var cafe = Point { x = 2, y = 1 };
var visited = List(*home);
rememberIfFar(&visited, *office, *cafe);
cafe.x = 9;
val view = items(visited);
val newest = view[1]; // MARK: newest
office = Point { x = 9, y = 9 };
val probeUse = newest.*.x;
