item Point = structure { x: int; y: int; };
item Tag = structure { anchor: *Point; size: int; };
item attach(arena: &Arena -> anchor.*, anchor: *Point, size: int): *Tag -> new arena.* = {
    return create(arena.*, Tag { anchor = anchor, size = size });
};
var pool = Arena();
val home = Point { x = 0, y = 0 };
var shop = Point { x = 5, y = 5 };
attach(&pool, *home, 1);
val second = attach(&pool, *shop, 2); // MARK: second
shop = Point { x = 9, y = 9 };
val probeUse = second.*.anchor.*.x + second.*.size;
