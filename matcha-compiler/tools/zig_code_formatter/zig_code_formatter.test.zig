const std = @import("std");
const ZigCodeFormatterUnderTest = @import("zig_code_formatter.zig").ZigCodeFormatter;

pub const ZigCodeFormatter = struct {
    pub const formatSource = struct {
        pub const control_flow = struct {
            test "puts the body of an if statement into braces" {
                const source =
                    \\fn run() void {
                    \\    if (is_done) stop();
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    if (is_done) {
                    \\        stop();
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "puts every branch of an if statement into braces" {
                const source =
                    \\fn run() void {
                    \\    if (is_first) start() else if (is_last) stop() else wait();
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    if (is_first) {
                    \\        start();
                    \\    } else if (is_last) {
                    \\        stop();
                    \\    } else {
                    \\        wait();
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "puts the bodies of nested loops into braces" {
                const source =
                    \\fn run() void {
                    \\    while (next()) |row| for (row) |cell| if (cell.is_empty) fill(cell);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    while (next()) |row| {
                    \\        for (row) |cell| {
                    \\            if (cell.is_empty) {
                    \\                fill(cell);
                    \\            }
                    \\        }
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps a switch in an if statement valid" {
                const source =
                    \\fn run() void {
                    \\    if (is_done) switch (state) {
                    \\        .open => close(),
                    \\        else => {},
                    \\    };
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    if (is_done) {
                    \\        switch (state) {
                    \\            .open => close(),
                    \\            else => {},
                    \\        }
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "puts a condition in a switch case into braces" {
                const source =
                    \\fn run() void {
                    \\    switch (state) {
                    \\        .open => if (is_done) close(),
                    \\        else => {},
                    \\    }
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    switch (state) {
                    \\        .open => {
                    \\            if (is_done) {
                    \\                close();
                    \\            }
                    \\        },
                    \\        else => {},
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "puts an exit after orelse and catch into braces" {
                const source =
                    \\fn run() void {
                    \\    const item = find() orelse return;
                    \\    use(item) catch |use_error| return report(use_error);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const item = find() orelse {
                    \\        return;
                    \\    };
                    \\    use(item) catch |use_error| {
                    \\        return report(use_error);
                    \\    };
                    \\}
                    \\
                , formatted_source);
            }

            test "puts an exit in an if value into braces" {
                const source =
                    \\fn run() void {
                    \\    const item = if (is_known) known_item else return;
                    \\    use(item);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const item = if (is_known) known_item else {
                    \\        return;
                    \\    };
                    \\    use(item);
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps a short if value on one line" {
                const source =
                    \\fn run() void {
                    \\    const item = if (is_known) known_item else default_item;
                    \\    use(item);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const item = if (is_known) known_item else default_item;
                    \\    use(item);
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps a comment behind its statement" {
                const source =
                    \\fn run() void {
                    \\    if (is_done) stop(); // nothing is left
                    \\    wait();
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    if (is_done) {
                    \\        stop();
                    \\    } // nothing is left
                    \\    wait();
                    \\}
                    \\
                , formatted_source);
            }
        };

        pub const lists = struct {
            test "puts two parameters below each other" {
                const source =
                    \\fn add(left: u8, right: u8) void {}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn add(
                    \\    left: u8,
                    \\    right: u8,
                    \\) void {}
                    \\
                , formatted_source);
            }

            test "keeps one parameter on one line" {
                const source =
                    \\fn negate(number: u8) void {}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn negate(number: u8) void {}
                    \\
                , formatted_source);
            }

            test "puts four arguments below each other" {
                const source =
                    \\fn run() void {
                    \\    draw(left, top, width, height);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    draw(
                    \\        left,
                    \\        top,
                    \\        width,
                    \\        height,
                    \\    );
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps three short arguments on one line" {
                const source =
                    \\fn run() void {
                    \\    draw(left, top, width);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    draw(left, top, width);
                    \\}
                    \\
                , formatted_source);
            }

            test "puts four fields below each other" {
                const source =
                    \\const area = .{ .left = 1, .top = 2, .width = 3, .height = 4 };
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\const area = .{
                    \\    .left = 1,
                    \\    .top = 2,
                    \\    .width = 3,
                    \\    .height = 4,
                    \\};
                    \\
                , formatted_source);
            }

            test "puts three values of a switch case below each other" {
                const source =
                    \\const is_open = switch (state) {
                    \\    .open, .opening, .ajar => true,
                    \\    .closed, .closing => false,
                    \\};
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\const is_open = switch (state) {
                    \\    .open,
                    \\    .opening,
                    \\    .ajar,
                    \\    => true,
                    \\    .closed, .closing => false,
                    \\};
                    \\
                , formatted_source);
            }
        };

        pub const blank_lines = struct {
            test "separates the last return of a function" {
                const source =
                    \\fn run() u8 {
                    \\    start();
                    \\    return 1;
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() u8 {
                    \\    start();
                    \\
                    \\    return 1;
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps a return that is the only statement" {
                const source =
                    \\fn run() u8 {
                    \\    return 1;
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() u8 {
                    \\    return 1;
                    \\}
                    \\
                , formatted_source);
            }

            test "keeps one statement together with the return of a guard" {
                const source =
                    \\fn run() u8 {
                    \\    if (is_done) {
                    \\        stop();
                    \\        return 1;
                    \\    }
                    \\
                    \\    return 2;
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() u8 {
                    \\    if (is_done) {
                    \\        stop();
                    \\        return 1;
                    \\    }
                    \\
                    \\    return 2;
                    \\}
                    \\
                , formatted_source);
            }

            test "separates the return of a guard from several statements" {
                const source =
                    \\fn run() void {
                    \\    if (is_done) {
                    \\        stop();
                    \\        report();
                    \\        return;
                    \\    }
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    if (is_done) {
                    \\        stop();
                    \\        report();
                    \\
                    \\        return;
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "adds a blank line after a guard" {
                const source =
                    \\fn run() void {
                    \\    while (true) {
                    \\        if (is_done) {
                    \\            break;
                    \\        }
                    \\        wait();
                    \\    }
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    while (true) {
                    \\        if (is_done) {
                    \\            break;
                    \\        }
                    \\
                    \\        wait();
                    \\    }
                    \\}
                    \\
                , formatted_source);
            }

            test "adds the blank line above the comment of a return" {
                const source =
                    \\fn run() u8 {
                    \\    start();
                    \\    // Nothing can fail here.
                    \\    return 1;
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() u8 {
                    \\    start();
                    \\
                    \\    // Nothing can fail here.
                    \\    return 1;
                    \\}
                    \\
                , formatted_source);
            }
        };

        pub const long_lines = struct {
            test "puts the arguments of a long call below each other" {
                const source =
                    \\fn run() void {
                    \\    const result = calculate(a_long_variable_name_that_takes_space_1, a_long_variable_name_that_takes_space_2, a_long_variable_name_that_takes_space_3);
                    \\    use(result);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const result = calculate(
                    \\        a_long_variable_name_that_takes_space_1,
                    \\        a_long_variable_name_that_takes_space_2,
                    \\        a_long_variable_name_that_takes_space_3,
                    \\    );
                    \\    use(result);
                    \\}
                    \\
                , formatted_source);
            }

            test "splits only a structure value in last position" {
                const source =
                    \\fn run() void {
                    \\    append(arena, .{ .first = a_long_variable_name_that_takes_space_1, .second = a_long_variable_name_that_takes_space_2, .third = 3 });
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    append(arena, .{
                    \\        .first = a_long_variable_name_that_takes_space_1,
                    \\        .second = a_long_variable_name_that_takes_space_2,
                    \\        .third = 3,
                    \\    });
                    \\}
                    \\
                , formatted_source);
            }

            test "splits a long condition at its operators" {
                const source =
                    \\fn run() void {
                    \\    const is_done = a_long_variable_name_that_takes_space_1 and a_long_variable_name_that_takes_space_2 and a_long_variable_name_that_takes_space_3;
                    \\    use(is_done);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const is_done = a_long_variable_name_that_takes_space_1 and
                    \\        a_long_variable_name_that_takes_space_2 and
                    \\        a_long_variable_name_that_takes_space_3;
                    \\    use(is_done);
                    \\}
                    \\
                , formatted_source);
            }

            test "splits a long if value into its branches" {
                const source =
                    \\fn run() void {
                    \\    const item = if (a_long_variable_name_that_takes_space_1) a_long_variable_name_that_takes_space_2 else a_long_variable_name_that_takes_space_3;
                    \\    use(item);
                    \\}
                    \\
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();

                const formatted_source = try ZigCodeFormatterUnderTest.init(arena.allocator()).formatSource(source);

                try std.testing.expectEqualStrings(
                    \\fn run() void {
                    \\    const item = if (a_long_variable_name_that_takes_space_1)
                    \\        a_long_variable_name_that_takes_space_2
                    \\    else
                    \\        a_long_variable_name_that_takes_space_3;
                    \\    use(item);
                    \\}
                    \\
                , formatted_source);
            }
        };
    };

    pub const listLineNumbersToSplitByHand = struct {
        test "lists a long line without a place to split it" {
            const source =
                \\const first = 1;
                \\const second = a_very_long_name.a_very_long_name.a_very_long_name.a_very_long_name.a_very_long_name.a_very_long_name.a_very_long_name.a_very_long_name;
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();

            const line_numbers = try ZigCodeFormatterUnderTest.init(arena.allocator()).listLineNumbersToSplitByHand(
                source,
            );

            try std.testing.expectEqualSlices(usize, &.{2}, line_numbers);
        }

        test "leaves out a line that is only long because of its text" {
            const source =
                \\const message = "a long text a long text a long text a long text a long text a long text a long text a long text a long text a long text a long text a long text";
            ;
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();

            const line_numbers = try ZigCodeFormatterUnderTest.init(arena.allocator()).listLineNumbersToSplitByHand(
                source,
            );

            try std.testing.expectEqualSlices(usize, &.{}, line_numbers);
        }
    };
};
