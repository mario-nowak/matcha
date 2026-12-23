item Point = structure { x: int; y: int; };
item Corners = structure { low: *Point; high: *Point; };
item cornersOf(points: []Point): Corners -> points[_] = {
    return Corners { low = *points[0], high = *points[1] };
};
item sumX(corners: *Corners): int = {
    return corners.*.low.*.x + corners.*.high.*.x;
};
var road = List(Point { x = 1, y = 0 }, Point { x = 2, y = 0 });
val first = cornersOf(items(road));
val before = sumX(*first);
append(road, Point { x = 10, y = 0 });
val writable = mutableItems(road);
writable[0].x = 4;
val grown = cornersOf(items(road));
val after = sumX(*grown);
