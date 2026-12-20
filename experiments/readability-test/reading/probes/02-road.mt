item Point = structure { x: int; y: int; };
item Line = structure { start: Point; end: Point; };
item endOr(line: *Line, fallback: *Point): *Point -> line.*.end, fallback.* = {
    if ? {
        return fallback;
    }
    return *line.*.end;
};
var road = Line { start = Point { x = 0, y = 0 }, end = Point { x = 5, y = 5 } };
var origin = Point { x = 0, y = 0 };
val target = endOr(*road, *origin); // MARK: target
road = Line { start = Point { x = 1, y = 1 }, end = Point { x = 2, y = 2 } };
val probeUse = target.*.x;
