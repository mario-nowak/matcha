item Point = structure { x: int; y: int; };
item Reading = union { Exact: int, Range: Point };
item lowOf(reading: *Reading, floor: *int): *int -> reading.*, floor.* = {
    match reading.* {
        Exact(value) => {
            return value;
        }
        Range(range) => {
            if ? {
                return floor;
            }
            return *range.*.x;
        }
    }
    return floor;
};
var sensor = Reading.Range(Point { x = 2, y = 9 });
val minimum = 0;
var backup = 4;
val low = lowOf(*sensor, *minimum); // MARK: low
sensor = Reading.Exact(9);
val probeUse = low.*;
