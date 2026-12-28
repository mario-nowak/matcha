item Point = structure { x: int; y: int; };
item Segment = structure { from: Point; to: Point; };
item clip(segment: *Segment, window: *Segment): *Point -> segment.* = {
    if ? {
        return *segment.*.to;
    }
    return *segment.*.from;
};
item widen(area: &Segment, step: *Point): unit = {
    area.*.to.x = area.*.to.x + step.*.x;
    area.*.to.y = area.*.to.y + step.*.y;
};
var road = Segment { from = Point { x = 0, y = 0 }, to = Point { x = 4, y = 4 } };
var rail = Segment { from = Point { x = 1, y = 5 }, to = Point { x = 8, y = 5 } };
var frame = Segment { from = Point { x = 0, y = 0 }, to = Point { x = 2, y = 2 } };
var focus = clip(*road, *frame);
var rounds = 0;
while ? {
    widen(&frame, focus);
    if ? {
        focus = clip(*rail, *frame);
    } else {
        focus = clip(*road, *frame);
    }
    rounds = rounds + 1;
}
val seen = focus.*.x + focus.*.y; // MARK: focus
road.to.x = seen;
focus = clip(*rail, *road);
widen(&frame, focus);
road.from.y = focus.*.y + rounds;
widen(&road, *frame.to);
rail.from.x = road.to.x;
