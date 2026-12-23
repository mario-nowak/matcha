item Point = structure { x: int; y: int; };
item Segment = structure { from: *Point; to: *Point; };
item midpoint(arena: *Arena, segment: *Segment): &Point -> new arena.* = {
    val sum = Point { x = segment.*.from.*.x + segment.*.to.*.x, y = segment.*.from.*.y + segment.*.to.*.y };
    return createMutable(arena.*, sum);
};
val pool = Arena();
val handle = *pool;
var start = Point { x = 0, y = 0 };
val end = createMutable(pool, Point { x = 8, y = 4 });
val path = Segment { from = *start, to = *end.* };
val middle = midpoint(handle, *path); // MARK: middle
start.x = 2;
end.*.x = 6;
middle.*.y = 1;
val x = middle.*.x + end.*.x + start.x;
