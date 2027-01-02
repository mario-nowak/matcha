const std = @import("std");
const printPossibleReferenceTargetsBeforeEachLine = @import("testing").printPossibleReferenceTargetsBeforeEachLine;
const setupReferenceAnalyzerFixture = @import("testing").setupReferenceAnalyzerFixture;

pub const ReferenceTargetAnalyzer = struct {
    pub const findPossibleReferenceTargets = struct {
        pub const straight_code = struct {
            test "finds the place that a reference was created from" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item Point = structure { x: i64; y: i64; };
                    \\item main(): unit = {
                    \\    val point = Point { x = 1, y = 2 };
                    \\    val reader = *point.y;
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\val point = Point { x = 1, y = 2 };
                    \\val reader = *point.y;
                    \\read(reader); | reader -> point.y
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }

            test "finds both paths to the target of a lent reference" {
                const source =
                    \\item increment(value: &i64): unit = { value.* = value.* + 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val lent = &writer.*;
                    \\    increment(lent);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\var count = 1;
                    \\val writer = &count;
                    \\val lent = &writer.*; | writer -> count
                    \\increment(lent); | lent -> writer.* or count
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }

            test "forgets a path when its reference is replaced" {
                const source =
                    \\item increment(value: &i64): unit = { value.* = value.* + 1; };
                    \\item main(): unit = {
                    \\    var first = 1;
                    \\    var second = 2;
                    \\    var writer = &first;
                    \\    val lent = &writer.*;
                    \\    writer = &second;
                    \\    increment(lent);
                    \\    increment(writer);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\var first = 1;
                    \\var second = 2;
                    \\var writer = &first;
                    \\val lent = &writer.*; | writer -> first
                    \\writer = &second; | lent -> writer.* or first
                    \\increment(lent); | writer -> second, lent -> first
                    \\increment(writer); | writer -> second
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }

            test "leaves out a reference after its last use" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val count = 1;
                    \\    val reader = *count;
                    \\    read(reader);
                    \\    val last = 2;
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\val count = 1;
                    \\val reader = *count;
                    \\read(reader); | reader -> count
                    \\val last = 2;
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }
        };

        pub const moves = struct {
            test "moves the targets of a write reference to the new variable" {
                const source =
                    \\item increment(value: &i64): unit = { value.* = value.* + 1; };
                    \\item main(): unit = {
                    \\    var count = 1;
                    \\    val writer = &count;
                    \\    val moved = writer;
                    \\    increment(moved);
                    \\    increment(writer);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\var count = 1;
                    \\val writer = &count;
                    \\val moved = writer; | writer -> count
                    \\increment(moved); | writer was moved, moved -> count
                    \\increment(writer); | writer was moved
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }

            test "keeps the targets of a read reference that is copied" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item main(): unit = {
                    \\    val count = 1;
                    \\    val reader = *count;
                    \\    val copied = reader;
                    \\    read(copied);
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\val count = 1;
                    \\val reader = *count;
                    \\val copied = reader; | reader -> count
                    \\read(copied); | reader -> count, copied -> count
                    \\read(reader); | reader -> count
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }
        };

        pub const branches = struct {
            test "finds the targets of both ways" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item check(): boolean = true;
                    \\item main(): unit = {
                    \\    val first = 1;
                    \\    val second = 2;
                    \\    var reader = *first;
                    \\    if check() {
                    \\        reader = *second;
                    \\    }
                    \\    read(reader);
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\val first = 1;
                    \\val second = 2;
                    \\var reader = *first;
                    \\if check() { | reader -> first
                    \\reader = *second;
                    \\read(reader); | reader -> first or second
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }
        };

        pub const loops = struct {
            test "finds a target from an earlier round" {
                const source =
                    \\item read(value: *i64): unit = unit;
                    \\item check(): boolean = true;
                    \\item main(): unit = {
                    \\    val first = 1;
                    \\    val second = 2;
                    \\    var reader = *first;
                    \\    while check() {
                    \\        read(reader);
                    \\        reader = *second;
                    \\    }
                    \\};
                ;
                var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena.deinit();
                var fixture = try setupReferenceAnalyzerFixture(&arena, source);
                const later_reference_uses = try fixture.later_reference_use_analyzer.findLaterReferenceUses(&fixture.main_function);

                const possible_reference_targets = try fixture.reference_target_analyzer.findPossibleReferenceTargets(&fixture.main_function, &later_reference_uses);

                try std.testing.expectEqualStrings(
                    \\val first = 1;
                    \\val second = 2;
                    \\var reader = *first;
                    \\while check() { | reader -> first or second
                    \\read(reader); | reader -> first or second
                    \\reader = *second;
                    \\
                , try printPossibleReferenceTargetsBeforeEachLine(&arena, &fixture, &possible_reference_targets));
            }
        };
    };
};
