item { printInt } = import "builtin";

item Size = structure {
    width: i64;
    height: i64;
};

item Shape = union {
    Empty,
    Square: i64,
    Rectangle: Size,

    item area(self: Shape): i64 = match self {
        .Empty => 0,
        .Square(side) => side * side,
        .Rectangle(size) => size.width * size.height,
    };
};

item main(): unit = {
    val shapes: [3]Shape = [.Square(2), .Rectangle(.{ width = 3, height = 4 }), .Empty];
    var total_area = 0;
    for shape in shapes {
        total_area += shape.area();
    }
    printInt(total_area);

    val original = Size { width = 1, height = 2 };
    var copied = original;
    copied.width = 9;
    printInt(original.width);
};
