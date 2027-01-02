const std = @import("std");
const expect = @import("testing").expect;
const setupUnsafeReferenceUseCheckerFixture = @import("testing").setupUnsafeReferenceUseCheckerFixture;

pub const UnsafeReferenceUseChecker = struct {
    pub const checkProgram = struct {
        pub const readers = struct {
            test "rejects a write while a reader is in use" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    count = 2;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'count' while a read reference to it is still in use", .span = .{ .line = 5 }, .notes = .{
                        .{ .message = "the reference is created here", .span = .{ .line = 4 } },
                        .{ .message = "the reference is still used here", .span = .{ .line = 6 } },
                    } },
                });
            }

            test "accepts a write after the last use of a reader" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    read(reader);
                    \\    count = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts several readers and a read of the variable" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val count = 1;
                    \\    val first = *count;
                    \\    val second = first;
                    \\    val copied = count;
                    \\    read(first);
                    \\    read(second);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts a write to the old target of a reader" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var old = 1;
                    \\    val new = 2;
                    \\    var reader = *old;
                    \\    read(reader);
                    \\    reader = *new;
                    \\    old = 3;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts a write to the old target before the reader gets a new one" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var first = 1;
                    \\    var second = 2;
                    \\    var reader = *first;
                    \\    read(reader);
                    \\    first = 3;
                    \\    reader = *second;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }
        };

        pub const writers = struct {
            test "rejects a read while a writer is in use" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val copied = count;
                    \\    write(writer);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot read 'count' while a write reference to it is still in use" },
                });
            }

            test "rejects a reader next to a writer in one call" {
                const source =
                    \\item copy(target: &i64, source: *i64): unit = { target.* = source.*; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    copy(&count, *count);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a read reference to 'count' while a write reference to it is still in use" },
                });
            }

            test "rejects the use of a writer after it was moved" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val moved = writer;
                    \\    write(writer);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "'writer' was moved and cannot be used anymore", .notes = .{
                        .{ .message = "it is moved here, '&writer.*' would lend it instead", .span = .{ .line = 5 } },
                    } },
                });
            }

            test "rejects a move in every round of a loop" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item writeTwice(writer: &i64): unit = {
                    \\    var round = 0;
                    \\    while round < 2 { write(writer); round += 1; }
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "'writer' was moved in an earlier round of the loop, '&writer.*' would lend it instead" },
                });
            }

            test "accepts a writer that is lent for a call and used again" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    write(&writer.*);
                    \\    write(writer);
                    \\    count = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts a write through a writer that is lent to itself" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    var writer = &count;
                    \\    writer = &writer.*;
                    \\    writer.* = 2;
                    \\    write(writer);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write through a writer while it is lent" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val lent = &writer.*;
                    \\    writer.* = 2;
                    \\    write(lent);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'writer.*' while a write reference to it is still in use" },
                });
            }

            test "rejects a write to the variable while its writer is lent" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val lent = &writer.*;
                    \\    count = 2;
                    \\    write(lent);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'count' while a write reference to it is still in use" },
                });
            }

            test "accepts a new target for a writer while the old target is still lent" {
                const source =
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var first = 1;
                    \\    var second = 2;
                    \\    var writer = &first;
                    \\    val lent = &writer.*;
                    \\    writer = &second;
                    \\    writer.* = 3;
                    \\    write(lent);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write to the variable before its writer writes again" {
                const source =
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    count = 2;
                    \\    writer.* = 3;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'count' while a write reference to it is still in use", .span = .{ .line = 4 } },
                });
            }

            test "rejects a move of a writer while its target is still read" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val reader = *writer.*;
                    \\    val moved = writer;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot move 'writer' while a read reference to 'writer.*' is still in use", .span = .{ .line = 6 } },
                });
            }
        };

        pub const parts = struct {
            test "accepts writers to two fields" {
                const source =
                    \\item Point = structure { x: i64; y: i64; item add(self: &Point, count: i64): unit = { self.*.x += count; }; item sum(self: *Point): i64 = self.*.x + self.*.y; };
                    \\item write(value: &i64): unit = { value.* = 1; };
                    \\item main(): unit = {
                    \\    var point = Point { x = 1, y = 2 };
                    \\    val x = &point.x;
                    \\    val y = &point.y;
                    \\    write(x);
                    \\    write(y);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write to a whole value while a field is lent" {
                const source =
                    \\item Point = structure { x: i64; y: i64; item add(self: &Point, count: i64): unit = { self.*.x += count; }; item sum(self: *Point): i64 = self.*.x + self.*.y; };
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var point = Point { x = 1, y = 2 };
                    \\    val x = *point.x;
                    \\    point = Point { x = 3, y = 4 };
                    \\    read(x);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'point' while a read reference to 'point.x' is still in use" },
                });
            }

            test "rejects a write to any element while one element is lent" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var numbers = [1, 2];
                    \\    val first = *numbers[0];
                    \\    numbers[1] = 3;
                    \\    read(first);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'numbers[_]' while a read reference to it is still in use" },
                });
            }

            test "accepts a new part for a text while a byte of the old part is lent" {
                const source =
                    \\item read(byte: *u8): unit = unit;
                    \\item main(): unit = {
                    \\    var text = "abc";
                    \\    val first = *text[0];
                    \\    text = text[1..];
                    \\    read(first);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "accepts a write reference to a text while a byte of it is lent" {
                const source =
                    \\item read(byte: *u8): unit = unit;
                    \\item shorten(text: &[]u8): unit = { text.* = text.*[1..]; };
                    \\item main(): unit = {
                    \\    var text = "abc";
                    \\    val first = *text[0];
                    \\    shorten(&text);
                    \\    read(first);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write to a field while the whole value is lent" {
                const source =
                    \\item Point = structure { x: i64; y: i64; };
                    \\item readPoint(point: *Point): unit = unit;
                    \\item main(): unit = {
                    \\    var point = Point { x = 1, y = 2 };
                    \\    val reader = *point;
                    \\    point.x = 3;
                    \\    readPoint(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'point.x' while a read reference to 'point' is still in use", .span = .{ .line = 6 } },
                });
            }
        };

        pub const methods = struct {
            test "accepts a method that writes to its receiver and gets a part of it" {
                const source =
                    \\item Point = structure { x: i64; y: i64; item add(self: &Point, count: i64): unit = { self.*.x += count; }; item sum(self: *Point): i64 = self.*.x + self.*.y; };
                    \\item main(): unit = {
                    \\    var point = Point { x = 1, y = 2 };
                    \\    point.add(point.x + point.sum());
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a method that writes while a field is lent" {
                const source =
                    \\item Point = structure { x: i64; y: i64; item add(self: &Point, count: i64): unit = { self.*.x += count; }; item sum(self: *Point): i64 = self.*.x + self.*.y; };
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var point = Point { x = 1, y = 2 };
                    \\    val x = *point.x;
                    \\    point.add(1);
                    \\    read(x);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot take a write reference to 'point' while a read reference to 'point.x' is still in use" },
                });
            }
        };

        pub const branches = struct {
            test "rejects a write to a target from only one branch" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item choose(flag: boolean): unit = {
                    \\    val first = 1;
                    \\    var second = 2;
                    \\    var reader = *first;
                    \\    if flag { reader = *second; }
                    \\    second = 3;
                    \\    read(reader);
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'second' while a read reference to it is still in use" },
                });
            }

            test "accepts a write in a branch that does not use the reader" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item choose(flag: boolean): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    if flag { count = 2; } else { read(reader); };
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }

            test "rejects a write in a loop when the next round uses the reader" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item repeat(flag: boolean): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    while flag {
                    \\        read(reader);
                    \\        count += 1;
                    \\    }
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'count' while a read reference to it is still in use" },
                });
            }

            test "rejects a write to the target that a reader got in an earlier round" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item check(): boolean = true;
                    \\item main(): unit = {
                    \\    var first = 1;
                    \\    var second = 2;
                    \\    var reader = *first;
                    \\    while check() {
                    \\        second = 3;
                    \\        read(reader);
                    \\        reader = *second;
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "cannot write to 'second' while a read reference to it is still in use", .span = .{ .line = 8 } },
                });
            }
        };

        pub const ended_variables = struct {
            test "rejects a reader of a variable from an inner block" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val outer = 1;
                    \\    var reader = *outer;
                    \\    {
                    \\        val inner = 2;
                    \\        reader = *inner;
                    \\    };
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'inner' is used after the end of its block", .span = .{ .line = 7 }, .notes = .{
                        .{ .message = "the reference is still used here", .span = .{ .line = 9 } },
                    } },
                });
            }

            test "rejects a reference as the result of the block of its target" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val reader = {
                    \\        val inner = 2;
                    \\        *inner
                    \\    };
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'inner' is used after the end of its block" },
                });
            }

            test "rejects a reader of a variable from a loop that is left" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val outer = 1;
                    \\    var reader = *outer;
                    \\    loop {
                    \\        val inner = 2;
                    \\        reader = *inner;
                    \\        leave;
                    \\    }
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'inner' is used after the end of its block" },
                });
            }

            test "rejects a reader of a variable from the round before" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item repeat(flag: boolean): unit = {
                    \\    val outer = 1;
                    \\    var reader = *outer;
                    \\    while flag {
                    \\        read(reader);
                    \\        val inner = 2;
                    \\        reader = *inner;
                    \\        continue;
                    \\    }
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'inner' is used after the end of its block" },
                });
            }

            test "rejects a reader of the item of a finished loop" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val outer = 1;
                    \\    var reader = *outer;
                    \\    for number in [1, 2] { reader = *number; }
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'number' is used after the end of its block" },
                });
            }

            test "rejects a reader of the payload of a finished match arm" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item Size = union { Known: i64, Unknown };
                    \\item measure(size: Size): unit = {
                    \\    val outer = 1;
                    \\    var reader = *outer;
                    \\    match size {
                    \\        .Known(count) => { reader = *count; },
                    \\        .Unknown => unit,
                    \\    };
                    \\    read(reader);
                    \\};
                    \\item main(): unit = {
                    \\    unit;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                const result = fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(result).toBeError(error.DiagnosticsEmitted);
                try expect(fixture.diagnostic_store.items()).toMatch(.{
                    .{ .message = "the reference to 'count' is used after the end of its block" },
                });
            }

            test "accepts a reader that is used up before the block ends" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    for number in [1, 2] {
                    \\        val reader = *number;
                    \\        read(reader);
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupUnsafeReferenceUseCheckerFixture(&arena, source);

                try fixture.unsafe_reference_use_checker.checkProgram(&fixture.lowered_program);

                try expect(fixture.diagnostic_store.items().len).toMatch(0);
            }
        };
    };
};
