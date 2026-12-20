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
origin = Point { x = 9, y = 9 };
val probeUse = clamp(1);
