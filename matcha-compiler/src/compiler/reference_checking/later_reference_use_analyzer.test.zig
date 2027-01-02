const std = @import("std");
const printLaterReferenceUsesBeforeEachLine = @import("testing").printLaterReferenceUsesBeforeEachLine;
const setupReferenceAnalyzerFixture = @import("testing").setupReferenceAnalyzerFixture;

pub const LaterReferenceUseAnalyzer = struct {
    pub const findLaterReferenceUses = struct {
        pub const straight_code = struct {
            test "finds a use from the creation of a reference to its last read" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    val copied = count;
                    \\    read(reader);
                    \\    count = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupReferenceAnalyzerFixture(&arena, source);

                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                try std.testing.expectEqualStrings(
                    \\var count = 1;
                    \\val reader = *count;
                    \\val copied = count; | reader
                    \\read(reader); | reader
                    \\count = 2;
                    \\
                , try printLaterReferenceUsesBeforeEachLine(&arena, &fixture, &later_reference_uses));
            }

            test "counts a write through a reference as a use of it" {
                const source =
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val one = 1;
                    \\    writer.* = one;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupReferenceAnalyzerFixture(&arena, source);

                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                try std.testing.expectEqualStrings(
                    \\var count = 1;
                    \\val writer = &count;
                    \\val one = 1; | writer
                    \\writer.* = one; | writer
                    \\
                , try printLaterReferenceUsesBeforeEachLine(&arena, &fixture, &later_reference_uses));
            }

            test "finds no use before the variable gets a new reference" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val first = 1;
                    \\    val second = 2;
                    \\    var reader = *first;
                    \\    read(reader);
                    \\    val third = 3;
                    \\    reader = *second;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupReferenceAnalyzerFixture(&arena, source);

                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                try std.testing.expectEqualStrings(
                    \\val first = 1;
                    \\val second = 2;
                    \\var reader = *first;
                    \\read(reader); | reader
                    \\val third = 3;
                    \\reader = *second;
                    \\read(reader); | reader
                    \\
                , try printLaterReferenceUsesBeforeEachLine(&arena, &fixture, &later_reference_uses));
            }
        };

        pub const branches = struct {
            test "finds a use that only one branch has" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item check(): boolean = true;
                    \\item main(): unit = {
                    \\    val count = 1;
                    \\    val reader = *count;
                    \\    val is_read = check();
                    \\    if is_read {
                    \\        read(reader);
                    \\    }
                    \\    val last = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupReferenceAnalyzerFixture(&arena, source);

                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                try std.testing.expectEqualStrings(
                    \\val count = 1;
                    \\val reader = *count;
                    \\val is_read = check(); | reader
                    \\if is_read { | reader
                    \\read(reader); | reader
                    \\val last = 2;
                    \\
                , try printLaterReferenceUsesBeforeEachLine(&arena, &fixture, &later_reference_uses));
            }
        };

        pub const loops = struct {
            test "finds a use in the next round" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item check(): boolean = true;
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val reader = *count;
                    \\    while check() {
                    \\        read(reader);
                    \\        count = 2;
                    \\    }
                    \\    count = 3;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                const fixture = try setupReferenceAnalyzerFixture(&arena, source);

                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                try std.testing.expectEqualStrings(
                    \\var count = 1;
                    \\val reader = *count;
                    \\while check() { | reader
                    \\read(reader); | reader
                    \\count = 2; | reader
                    \\count = 3;
                    \\
                , try printLaterReferenceUsesBeforeEachLine(&arena, &fixture, &later_reference_uses));
            }
        };
    };
};
