item Point = structure { x: int; y: int; };
item Label = structure { anchor: *Point; size: int; };
item Layer = structure { top: *Label; bottom: *Label; };
item widest(stack: *Layer): int = {
    var size = stack.*.top.*.size;
    if ? {
        size = stack.*.bottom.*.size;
    }
    return size;
};
var home = Point { x = 1, y = 1 };
val shop = Point { x = 5, y = 2 };
var park = Point { x = 3, y = 8 };
var homeLabel = Label { anchor = *home, size = 2 };
val shopLabel = Label { anchor = *shop, size = 3 };
val layer = Layer { top = *homeLabel, bottom = *shopLabel };
val view = *layer;
val corner = view.*.top.*.anchor; // MARK: corner
homeLabel = Label { anchor = *park, size = 9 };
val probeUse = corner.*.x;
