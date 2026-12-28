item Point = structure { x: int; y: int; };
val low = Point { x = 1, y = 1 };
var high = Point { x = 9, y = 9 };
var origin = Point { x = 0, y = 0 };
var total = 0;
var bound = *low;
if ? {
    bound = *high;
}
val clamp = (value: int) => {
    if ? {
        return bound.*.x;
    }
    return value;
}; // MARK: clamp
var add = (amount: int) => { total = total + amount; };
add(clamp(5));
add(clamp(origin.y));
origin.x = clamp(origin.x + 3);
add(origin.x);
total = total + 1;
val shift = (point: &Point) => {
    point.*.x = point.*.x + total;
    point.*.y = point.*.y + clamp(point.*.y);
};
shift(&origin);
bound = *origin;
high.y = total;
val spread = high.x + bound.*.y;
