const e2e = @import("helpers.zig");

pub const integers = struct {
    pub const overflow = struct {
        test "stops the program at the operator" {
            inline for (.{
                .{ .integer_type = "u8", .start = "255", .operation = "value + 1" },
                .{ .integer_type = "u8", .start = "0", .operation = "value - 1" },
                .{ .integer_type = "i8", .start = "64", .operation = "value * 2" },
                .{ .integer_type = "i64", .start = "9223372036854775807", .operation = "value + 1" },
                .{ .integer_type = "u64", .start = "18446744073709551615", .operation = "value + 1" },
                .{ .integer_type = "i16", .start = "-32768", .operation = "value / -1" },
            }) |case| {
                const source = "item compute(value: " ++ case.integer_type ++ "): " ++ case.integer_type ++ " =\n" ++
                    "    " ++ case.operation ++ ";\n" ++
                    "item main(): unit = { val result = compute(" ++ case.start ++ "); };\n";

                var result = try e2e.runSource("integer_overflow.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "runtime error: integer overflow\n  --> ");
                try e2e.expectContains(result.stderr, "/integer_overflow.mt:2:11\n");
            }
        }

        test "stops the program when it negates the smallest value" {
            const source =
                \\item negate(value: i32): i32 = -value;
                \\item main(): unit = { val result = negate(-2147483648); };
            ;

            var result = try e2e.runSource("negation_overflow.mt", source);
            defer result.deinit();

            try e2e.expectRuntimeError(&result, "runtime error: integer overflow\n  --> ");
        }
    };

    pub const types_without_a_sign = struct {
        test "treats large values as positive numbers" {
            const source =
                \\item { printInt } = import "builtin";
                \\item check(large: u8, small: u8): unit = {
                \\    if large > small { printInt(1); }
                \\    if large / small == 100 { printInt(2); }
                \\    if large % 7 == 4 { printInt(3); }
                \\    printInt(match large { 200 => 4, else => 0 });
                \\};
                \\item main(): unit = check(200, 2);
            ;

            var result = try e2e.runSource("large_unsigned_values.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "1\n2\n3\n4\n");
        }
    };

    pub const structures = struct {
        test "copies and compares fields of different sizes" {
            const source =
                \\item { printInt } = import "builtin";
                \\item Mixed = structure { flag: boolean; wide: u32; byte: u8; long: i64; short: i16; };
                \\item Holder = union { Bytes: [3]u8, Mixed: Mixed };
                \\item main(): unit = {
                \\    val first = Mixed { flag = true, wide = 4000000000, byte = 255, long = -1, short = -300 };
                \\    var second = first;
                \\    if first == second { printInt(1); }
                \\    second.byte = 254;
                \\    if first != second { printInt(2); }
                \\    match Holder.Mixed(second) {
                \\        .Bytes(bytes) => printInt(bytes.length),
                \\        .Mixed(mixed) => printInt(mixed.long),
                \\    };
                \\};
            ;

            var result = try e2e.runSource("fields_of_different_sizes.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "1\n2\n-1\n");
        }
    };

    pub const indexes = struct {
        test "reads an element with an index of any integer type" {
            const source =
                \\item { printInt } = import "builtin";
                \\item main(): unit = {
                \\    val values = [
                \\        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69,
                \\        70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139,
                \\        140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199,
                \\    ];
                \\    val byte: u8 = 199;
                \\    val short: i16 = 1;
                \\    printInt(values[byte]);
                \\    printInt(values[short]);
                \\};
            ;

            var result = try e2e.runSource("integer_index_types.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "199\n1\n");
        }

        test "reports an index that is out of bounds with its value" {
            inline for (.{
                .{ .integer_type = "i8", .index = "-1" },
                .{ .integer_type = "u8", .index = "255" },
                .{ .integer_type = "u64", .index = "18446744073709551615" },
            }) |case| {
                const source = "item read(index: " ++ case.integer_type ++ "): i64 = [1, 2, 3][index];\n" ++
                    "item main(): unit = { val result = read(" ++ case.index ++ "); };\n";

                var result = try e2e.runSource("integer_index.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "index " ++ case.index ++ " is out of bounds for length 3");
            }
        }
    };
};
