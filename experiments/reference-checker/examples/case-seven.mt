// The draft's case 7, with a body that stores on one path only.
item Point = structure { x: int; y: int; };
item Selection = structure { target: *Point; };
item maybeSelect(selection: &Selection { target -> point.* }, point: *Point): unit = {
    if ? {
        selection.*.target = point;
    }
};
var left = Point { x = 1, y = 1 };
var right = Point { x = 2, y = 2 };
var chosen = Selection { target = *left };
maybeSelect(&chosen, *right);
left.x = 4;
val x = chosen.target.*.x;
