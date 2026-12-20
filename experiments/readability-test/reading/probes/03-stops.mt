item Point = structure { x: int; y: int; };
item Ends = structure { first: *Point; last: *Point; };
item endsOf(points: []Point, fallback: *Point): Ends { first -> points[_], last -> points[_], last -> fallback.* } = {
    var ends = Ends { first = *points[0], last = fallback };
    if ? {
        ends.last = *points[1];
    }
    return ends;
};
var stops = List(Point { x = 1, y = 1 }, Point { x = 2, y = 2 });
val origin = Point { x = 0, y = 0 };
val bounds = endsOf(items(stops), *origin); // MARK: bounds.first
append(stops, Point { x = 9, y = 9 });
val probeUse = bounds.first.*.x;
