item Point = structure { x: int; y: int; };
item Pin = structure { spot: *Point; weight: int; };
item Board = moving structure { active: &Pin; pinned: *Pin; };
item heavier(plan: *Board): int = {
    var heaviest = plan.*.active.*.weight;
    if ? {
        heaviest = plan.*.pinned.*.weight;
    }
    return heaviest;
};
var dock = Point { x = 1, y = 0 };
val mill = Point { x = 6, y = 2 };
var gate = Point { x = 3, y = 3 };
var first = Pin { spot = *dock, weight = 1 };
var second = Pin { spot = *mill, weight = 2 };
val board = Board { active = &first, pinned = *second };
val desk = *board;
val anchor = desk.*.pinned.*.spot; // MARK: anchor
val load = heavier(desk);
board.active.*.weight = load + anchor.*.x;
board.active.*.spot = *gate;
val drift = board.pinned.*.weight + board.active.*.spot.*.y;
first.weight = drift;
second.weight = anchor.*.y;
var path = first.spot.*.x;
while ? {
    path = path + anchor.*.x;
}
dock.y = path;
gate.x = second.weight;
