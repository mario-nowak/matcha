const e2e = @import("helpers.zig");

pub const Matcha = struct {
    pub const run = struct {
        pub const copies = struct {
            test "changes only the copy when a structure is assigned" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item main(): unit = {
                    \\    val original = Point { x = 1, y = 2 };
                    \\    var copied = original;
                    \\    copied.x = 9;
                    \\    printInt(original.x);
                    \\    printInt(copied.x);
                    \\    printInt(copied.y);
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n9\n2\n");
            }

            test "changes only the copy when an array is assigned" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    val original = [1, 2, 3];
                    \\    var copied = original;
                    \\    copied[1] = 9;
                    \\    printInt(original[1]);
                    \\    printInt(copied[1]);
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "2\n9\n");
            }

            test "changes only one element when an array holds structures" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1, y = 2 };
                    \\    var points = [point, point];
                    \\    points[0].x = 9;
                    \\    printInt(points[0].x);
                    \\    printInt(points[1].x);
                    \\    printInt(point.x);
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "9\n1\n1\n");
            }

            test "keeps the items of a for loop when the body writes to the array" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    var numbers = [1, 2, 3];
                    \\    for number in numbers {
                    \\        numbers[2] = 9;
                    \\        printInt(number);
                    \\    }
                    \\    printInt(numbers[2]);
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n2\n3\n9\n");
            }

            test "keeps the payload of a match when the subject is assigned" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Maybe = union { None, Some: int };
                    \\item main(): unit = {
                    \\    var maybe = Maybe.Some(4);
                    \\    match maybe {
                    \\        .None => unit,
                    \\        .Some(value) => { maybe = .None; printInt(value); },
                    \\    };
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "4\n");
            }
        };

        pub const functions = struct {
            test "returns a structure that is independent of the arguments" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item moveRight(point: Point): Point = { var moved = point; moved.x += 1; return moved; };
                    \\item main(): unit = {
                    \\    val start = Point { x = 1, y = 2 };
                    \\    val end = moveRight(moveRight(start));
                    \\    printInt(start.x);
                    \\    printInt(end.x);
                    \\    printInt(end.y);
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n3\n2\n");
            }

            test "passes and returns arrays and unions" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Pair = union { None, Both: [2]int };
                    \\item swap(pair: Pair): Pair = match pair {
                    \\    .None => .None,
                    \\    .Both(values) => .Both([values[1], values[0]]),
                    \\};
                    \\item main(): unit = {
                    \\    printInt(match swap(.Both([1, 2])) { .None => 0, .Both(values) => values[0] * 10 + values[1] });
                    \\    printInt(match swap(.None) { .None => 0, .Both(values) => values[0] });
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "21\n0\n");
            }

            test "keeps the values of each call when a function calls itself" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item sum(point: Point): int = match point.x {
                    \\    0 => point.y,
                    \\    else => sum(.{ x = point.x - 1, y = point.y + point.x }) + point.x - point.x,
                    \\};
                    \\item main(): unit = {
                    \\    printInt(sum(.{ x = 4, y = 0 }));
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "10\n");
            }
        };

        pub const equality = struct {
            test "compares structures by their contents" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1, y = 2 };
                    \\    val same = Point { x = 1, y = 2 };
                    \\    val other = Point { x = 1, y = 3 };
                    \\    printInt(if point == same { 1 } else { 0 });
                    \\    printInt(if point == other { 1 } else { 0 });
                    \\    printInt(if point != other { 1 } else { 0 });
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n0\n1\n");
            }

            test "compares arrays by their contents" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Point = structure { x: int; y: int; };
                    \\item main(): unit = {
                    \\    val points = [Point { x = 1, y = 2 }, Point { x = 3, y = 4 }];
                    \\    var others = points;
                    \\    printInt(if points == others { 1 } else { 0 });
                    \\    others[1].y = 5;
                    \\    printInt(if points == others { 1 } else { 0 });
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n0\n");
            }

            test "compares only the payload of the active case" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Value = union { Nothing, Number: int, Pair: [2]int };
                    \\item Holder = structure { value: Value; };
                    \\item make(value: Value): Holder = .{ value = value };
                    \\item main(): unit = {
                    \\    var holder = make(.Pair([1, 2]));
                    \\    holder.value = .Number(1);
                    \\    printInt(if holder == make(.Number(1)) { 1 } else { 0 });
                    \\    printInt(if holder == make(.Number(2)) { 1 } else { 0 });
                    \\    printInt(if holder == make(.Nothing) { 1 } else { 0 });
                    \\    holder.value = .Nothing;
                    \\    printInt(if holder == make(.Nothing) { 1 } else { 0 });
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n0\n0\n1\n");
            }
        };

        pub const layout = struct {
            test "keeps neighboring values apart when their sizes differ" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item Mixed = structure { first: boolean; number: int; nothing: unit; last: boolean; };
                    \\item Slot = union { Flag: boolean, Whole: Mixed, Row: [3]boolean };
                    \\item count(flag: boolean): int = if flag { 1 } else { 0 };
                    \\item read(slot: Slot): int = match slot {
                    \\    .Flag(flag) => count(flag),
                    \\    .Whole(mixed) => count(mixed.first) + mixed.number * 10 + count(mixed.last) * 100,
                    \\    .Row(row) => count(row[0]) + count(row[1]) * 10 + count(row[2]) * 100,
                    \\};
                    \\item main(): unit = {
                    \\    val mixed = Mixed { first = true, number = -1, nothing = unit, last = true };
                    \\    var slots = [Slot.Whole(mixed), Slot.Row([true, false, true]), Slot.Flag(true), Slot.Whole(mixed)];
                    \\    slots[1] = .Row([true, true, true]);
                    \\    for slot in slots { printInt(read(slot)); }
                    \\};
                ;

                var result = try e2e.runSource("values.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "91\n111\n1\n91\n");
            }
        };
    };
};
