item Point = structure { x: int; y: int; };
item Cursor = moving structure { focus: &Point; hint: *Point; };
val first = Point { x = 1, y = 2 };
var second = Point { x = 4, y = 1 };
var third = Point { x = 0, y = 7 };
var note = Point { x = 2, y = 2 };
var guide = *first;
var steps = 0;
while ? {
    if ? {
        guide = *second;
    } else {
        guide = *note;
    }
    steps = steps + 1;
}
val cursor = Cursor { focus = &third, hint = guide }; // MARK: cursor.hint
second = Point { x = 9, y = 9 };
val probeUse = cursor.hint.*.x;
