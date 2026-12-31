item { printInt } = import "builtin";
item { Point, Shape, scaled, measure } = import "geometry.mt";

item measureTwice(shape: Shape): i64 = measure(shape) + measure(shape);

// geometry.mt also defines a function named `double`, without exporting it.
item double(value: i64): i64 = value * 100;

item main(): unit = {
    val point: Point = .{
        x = 1,
        y = 2,
    };
    printInt(measure(Shape.Dot(scaled(point))));
    printInt(measure(Shape.Empty));
    printInt(measureTwice(Shape.Dot(point)));
    printInt(double(3));
};
