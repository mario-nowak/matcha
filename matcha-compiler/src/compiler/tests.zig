const std = @import("std");

comptime {
    _ = @import("testing/expect.test.zig");
    referenceAllTestsRecursive(@import("testing/program_helpers.test.zig"));
    referenceAllTestsRecursive(@import("diagnostics/diagnostic_renderer.test.zig"));
    referenceAllTestsRecursive(@import("lexing/lexer.test.zig"));
    referenceAllTestsRecursive(@import("parsing/type_expression_parser.test.zig"));
    referenceAllTestsRecursive(@import("parsing/parser.test.zig"));
    referenceAllTestsRecursive(@import("parsing/pattern_parser.test.zig"));
    referenceAllTestsRecursive(@import("loading/module_loader.test.zig"));
    _ = @import("pipeline.test.zig");
    referenceAllTestsRecursive(@import("semantic_analysis/control_flow/structural_validator.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/name_resolution/name_resolver.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/type_checking/node_type_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/main_function_finder.test.zig"));
    referenceAllTestsRecursive(@import("program_lowering/program_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("reference_checking/later_reference_use_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("reference_checking/reference_target_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("reference_checking/unsafe_reference_use_checker.test.zig"));
    referenceAllTestsRecursive(@import("llvm_ir_rendering/module_name_renderer.test.zig"));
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
