const std = @import("std");

comptime {
    _ = @import("diagnostic_format.test.zig");
    _ = @import("syntax.test.zig");
    _ = @import("binding.test.zig");
    referenceAllTestsRecursive(@import("operator.test.zig"));
    referenceAllTestsRecursive(@import("control_flow.test.zig"));
    _ = @import("match.test.zig");
    referenceAllTestsRecursive(@import("functions.test.zig"));
    _ = @import("arrays.test.zig");
    _ = @import("structures.test.zig");
    _ = @import("runtime.test.zig");
    _ = @import("smoke.test.zig");
    _ = @import("unit_type.test.zig");
    referenceAllTestsRecursive(@import("cli.test.zig"));
    referenceAllTestsRecursive(@import("integers.test.zig"));
    referenceAllTestsRecursive(@import("strings.test.zig"));
    referenceAllTestsRecursive(@import("references.test.zig"));
    referenceAllTestsRecursive(@import("pattern_matching.test.zig"));
    referenceAllTestsRecursive(@import("modules.test.zig"));
    referenceAllTestsRecursive(@import("values.test.zig"));
}

/// Test blocks inside nested structs are only analyzed when the struct is referenced.
/// This references every public container in a test file, so nested scopes need `pub`.
fn referenceAllTestsRecursive(comptime T: type) void {
    inline for (comptime std.meta.declarations(T)) |declaration_name| {
        const value = @field(T, declaration_name);
        if (@TypeOf(value) == type and @typeInfo(value) == .@"struct") {
            referenceAllTestsRecursive(value);
        }
    }
}
