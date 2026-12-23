item Point = structure { x: int; y: int; };
item Editor = moving structure { target: &Point; guide: *Point; };
item nudge(target: &Point, guide: *Point): unit = {
    target.*.x = target.*.x + guide.*.x;
    target.*.y = target.*.y + guide.*.y;
};
item snap(point: &Point, grid: int): &int -> point.*.x = {
    if ? {
        point.*.y = grid;
    }
    return &point.*.x;
};
var cursor = Point { x = 1, y = 1 };
var ruler = Point { x = 2, y = 0 };
var spare = Point { x = 0, y = 3 };
var step = 4;
val editor = Editor { target = &cursor, guide = *ruler };
nudge(&editor.target.*, editor.guide);
val tip = snap(&editor.target.*, step); // MARK: tip
step = 2;
tip.* = tip.* + step;
spare.x = tip.*;
editor.target.*.y = spare.x;
nudge(&editor.target.*, *spare);
ruler.y = 5;
spare.y = editor.guide.*.y;
nudge(&editor.target.*, *ruler);
