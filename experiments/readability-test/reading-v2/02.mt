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
val homeLabel = Label { anchor = *home, size = 2 };
val shopLabel = Label { anchor = *shop, size = 3 };
val layer = Layer { top = *homeLabel, bottom = *shopLabel };
val view = *layer;
val corner = view.*.top.*.anchor; // MARK: corner
var width = widest(view);
var height = park.y;
while ? {
    park.x = park.x + width;
    height = height + park.x;
}
if ? {
    park.y = height;
    width = width + 1;
}
home.y = park.y + width;
val area = width + height;
val reach = corner.*.x + area;
