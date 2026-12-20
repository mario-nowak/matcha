item Point = structure { x: int; y: int; };
item Selection = structure { target: *Point; };
item selectIfHigher(selection: &Selection { target -> point.* }, point: *Point): unit = {
    if ? {
        selection.*.target = point;
    }
};
val left = Point { x = 1, y = 1 };
var middle = Point { x = 2, y = 5 };
val right = Point { x = 3, y = 2 };
var chosen = Selection { target = *left };
selectIfHigher(&chosen, *middle);
selectIfHigher(&chosen, *right);
val picked = chosen.target; // MARK: picked
chosen = Selection { target = *left };
val probeUse = picked.*.y;
