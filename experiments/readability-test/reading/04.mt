item Point = structure { x: int; y: int; };
item Extremes = structure { lowest: *Point; highest: *Point; };
var samples = List(Point { x = 1, y = 4 }, Point { x = 2, y = 9 }, Point { x = 3, y = 1 });
var archive = List(Point { x = 0, y = 0 });
val view = items(samples);
var range = Extremes { lowest = *view[0], highest = *view[0] };
var index = 1;
while ? {
    if ? {
        range.lowest = *view[index];
    }
    if ? {
        range.highest = *view[index];
    }
    index = index + 1;
}
val total = range.highest.*.y + range.lowest.*.y; // MARK: range.highest
append(archive, Point { x = 4, y = total });
val peak = range.highest.*.x;
append(samples, Point { x = peak, y = 0 });
