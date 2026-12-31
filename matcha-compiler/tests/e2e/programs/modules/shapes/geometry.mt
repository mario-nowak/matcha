export item Point = structure {
    x: i64;
    y: i64;

    item length(self: Point): i64 = self.x * self.x + self.y * self.y;
};

export item Shape = union {
    Dot: Point,
    Empty,
};

item double(value: i64): i64 = value * 2;

export item scaled(point: Point): Point = .{
    x = double(point.x),
    y = double(point.y),
};

export item measure(shape: Shape): i64 = match shape {
    .Dot(point) => point.length(),
    .Empty => 0,
};
