const std = @import("std");

pub fn expect(actual: anytype) Expectation(@TypeOf(actual)) {
    return .{ .actual = actual };
}

// Return a wrapper type for the actual value's type. No allocation is needed.
fn Expectation(comptime T: type) type {
    return struct {
        actual: T,

        // Expected structs specify fields to compare. Omitted fields remain unchecked.
        // Expected tuples match entire slices, including their length and element order.
        pub fn toMatch(self: @This(), expected: anytype) error{TestExpectedEqual}!void {
            try expectValue(self.actual, expected);
        }

        pub fn toMatchMap(self: @This(), expected: anytype) error{TestExpectedEqual}!void {
            try std.testing.expectEqual(expected.len, self.actual.count());
            inline for (expected, 0..) |entry, index| {
                const actual_value = self.actual.getPtr(entry.key) orelse {
                    std.debug.print("Missing map key: {any}\n", .{entry.key});
                    return error.TestExpectedEqual;
                };
                inline for (expected, 0..) |previous, previous_index| {
                    if (previous_index < index and self.actual.getPtr(previous.key) == actual_value) {
                        std.debug.print("Duplicate expected map key: {any}\n", .{entry.key});
                        return error.TestExpectedEqual;
                    }
                }
                expectValue(actual_value.*, entry.value) catch |err| {
                    std.debug.print("Mismatch at map key: {any}\n", .{entry.key});
                    return err;
                };
            }
        }

        pub fn toBeError(self: @This(), expected: anyerror) !void {
            try std.testing.expectError(expected, self.actual);
        }
    };
}

fn expectValue(actual: anytype, expected: anytype) error{TestExpectedEqual}!void {
    // Types are known at compile time. Actual values are checked at runtime.
    const Actual = @TypeOf(actual);
    const Expected = @TypeOf(expected);
    switch (@typeInfo(Actual)) {
        .@"struct" => {
            if (@typeInfo(Expected) != .@"struct") {
                @compileError("expect a struct-shaped value for " ++ @typeName(Actual));
            }
            // Each iteration uses a different field name and potentially a different type.
            // `inline for` generates a comparison for each expected field at compile time.
            inline for (@typeInfo(Expected).@"struct".field_names) |field_name| {
                if (!@hasField(Actual, field_name)) {
                    @compileError("unknown field '" ++ field_name ++ "' on " ++ @typeName(Actual));
                }
                expectValue(@field(actual, field_name), @field(expected, field_name)) catch |err| {
                    std.debug.print("Mismatch in field '{s}'\n", .{field_name});
                    return err;
                };
            }
        },
        .@"union" => |info| {
            const Tag = info.tag_type orelse @compileError("structural matching requires tagged unions");
            // A bare enum literal can match a case with no payload.
            if (@typeInfo(Expected) == .enum_literal) {
                const case_name = @tagName(expected);
                if (!@hasField(Actual, case_name)) {
                    @compileError("unknown union case '" ++ case_name ++ "' on " ++ @typeName(Actual));
                }
                if (@TypeOf(@field(actual, case_name)) != void) {
                    @compileError("provide a payload expectation for union case '" ++ case_name ++ "'");
                }
                return std.testing.expectEqual(@as(Tag, expected), std.meta.activeTag(actual));
            }
            if (@typeInfo(Expected) != .@"struct" or @typeInfo(Expected).@"struct".field_names.len != 1) {
                @compileError("expect exactly one case for " ++ @typeName(Actual));
            }
            const case_name = @typeInfo(Expected).@"struct".field_names[0];
            if (!@hasField(Actual, case_name)) {
                @compileError("unknown union case '" ++ case_name ++ "' on " ++ @typeName(Actual));
            }
            // Check the active tag before reading its payload.
            try std.testing.expectEqual(@field(Tag, case_name), std.meta.activeTag(actual));
            try expectValue(@field(actual, case_name), @field(expected, case_name));
        },
        .pointer => |info| switch (info.size) {
            // The expectation describes the pointed-to value, not an address.
            .one => try expectValue(actual.*, expected),
            .slice => {
                if (info.child == u8) {
                    return std.testing.expectEqualStrings(expected, actual);
                }
                if (@typeInfo(Expected) != .@"struct" or !@typeInfo(Expected).@"struct".is_tuple) {
                    @compileError("expect a tuple .{ ... } for " ++ @typeName(Actual));
                }
                const element_names = @typeInfo(Expected).@"struct".field_names;
                try std.testing.expectEqual(element_names.len, actual.len);
                inline for (element_names, 0..) |element_name, index| {
                    expectValue(actual[index], @field(expected, element_name)) catch |err| {
                        std.debug.print("Mismatch at index {d}\n", .{index});
                        return err;
                    };
                }
            },
            else => @compileError("structural matching requires single-item pointers or slices"),
        },
        .optional => {
            if (Expected == @TypeOf(null)) {
                return std.testing.expectEqual(true, actual == null);
            }
            try std.testing.expectEqual(false, actual == null);
            try expectValue(actual.?, expected);
        },
        // Coerce literals such as .add or 42 to the actual enum or integer type.
        else => try std.testing.expectEqualDeep(@as(Actual, expected), actual),
    }
}
