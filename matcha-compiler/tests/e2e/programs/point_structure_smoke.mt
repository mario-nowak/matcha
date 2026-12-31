item { printInt } = import "builtin";

item Point = structure {
    x: i64;
    y: i64;

    item origin(): Point = .{
        x = 0,
        y = 0,
    };

    item inverted(self: Point): Point = .{
        x = -self.x,
        y = -self.y,
    };

    item movedBy(self: Point, other: Point): Point = .{
        x = self.x + other.x,
        y = self.y + other.y,
    };

    item length(self: Point): i64 = self.x * self.x + self.y * self.y;

    item print(self: Point): unit = {
        printInt(self.x);
        printInt(self.y);
        printInt(self.length());
    };
};

item main(): unit = {
    val origin = Point.origin();
    val offset: Point = .{
        x = 3,
        y = 6,
    };
    val other_point = origin.movedBy(offset).inverted();
    other_point.print();
};
