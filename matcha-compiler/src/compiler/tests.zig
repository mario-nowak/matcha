const std = @import("std");

comptime {
    _ = @import("testing/expect.test.zig");
    referenceAllTestsRecursive(@import("testing/program_helpers.test.zig"));
    referenceAllTestsRecursive(@import("diagnostics/diagnostic_renderer.test.zig"));
    referenceAllTestsRecursive(@import("lexing/lexer.test.zig"));
    _ = @import("parsing/type_expression_parser.test.zig");
    referenceAllTestsRecursive(@import("parsing/parser.test.zig"));
    referenceAllTestsRecursive(@import("parsing/pattern_parser.test.zig"));
    referenceAllTestsRecursive(@import("loading/module_loader.test.zig"));
    _ = @import("pipeline.test.zig");
    referenceAllTestsRecursive(@import("semantic_analysis/control_flow/structural_validator.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/control_flow/exit_behavior_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/name_resolution/name_resolver.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/type_checking/node_type_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("semantic_analysis/runtime_representation/runtime_representation_analyzer.test.zig"));
    referenceAllTestsRecursive(@import("program_lowering/program_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/call_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/member_access_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/place_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/binary_operation_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/structure_layout_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/function_layout_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/lowering/module_name_lowerer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/rendering/structure_type_renderer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/rendering/string_literal_renderer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/rendering/runtime_symbol_renderer.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/emission/function_ir_builder.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/emission/runtime_call_emitter.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/emission/function_symbol_generator.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/llvm_ir_code_generator.test.zig"));
    referenceAllTestsRecursive(@import("llvm_codegen/rendering/union_type_renderer.test.zig"));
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
