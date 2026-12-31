const std = @import("std");
const program_lowering = @import("program_lowering");
const runtime_symbols = @import("runtime_symbols");
const symbols = @import("symbols");

const EqualityFunctionRenderer = @import("equality_function_renderer.zig").EqualityFunctionRenderer;
const FunctionRenderer = @import("function_renderer.zig").FunctionRenderer;
const FunctionSignatures = @import("function_signatures.zig").FunctionSignatures;
const SourcePathRenderer = @import("source_path_renderer.zig").SourcePathRenderer;
const StringLiteralRenderer = @import("string_literal_renderer.zig").StringLiteralRenderer;
const TypeLayouts = @import("type_layouts.zig").TypeLayouts;

const runtime_declarations = std.fmt.comptimePrint(
    \\declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
    \\declare void @{s}(i64)
    \\declare void @{s}(ptr)
    \\declare void @{s}(ptr, i64, i64, i64, i64, i1 zeroext, i64)
    \\declare void @{s}(ptr, i64, i64, i64, i64, i1 zeroext, i64, i1 zeroext, i64)
    \\declare void @{s}(ptr, i64, i64, i64)
    \\declare void @{s}(ptr, i64, i64, i64)
    \\
, .{
    runtime_symbols.builtin_print_int_function_name,
    runtime_symbols.builtin_print_string_function_name,
    runtime_symbols.runtime_panic_index_out_of_bounds_function_name,
    runtime_symbols.runtime_panic_range_out_of_bounds_function_name,
    runtime_symbols.runtime_panic_division_by_zero_function_name,
    runtime_symbols.runtime_panic_integer_overflow_function_name,
}) ++ overflow_intrinsic_declarations;

// Older LLVM versions need a declaration for every intrinsic.
const overflow_intrinsic_declarations = block: {
    var declarations: []const u8 = "";
    for (std.enums.values(symbols.IntegerType)) |integer_type| {
        for ([_][]const u8{ "add", "sub", "mul" }) |operation| {
            const bit_count = integer_type.getBitCount();
            declarations = declarations ++ std.fmt.comptimePrint("declare {{ i{d}, i1 }} @llvm.{s}{s}.with.overflow.i{d}(i{d}, i{d})\n", .{
                bit_count,
                if (integer_type.isSigned()) "s" else "u",
                operation,
                bit_count,
                bit_count,
                bit_count,
            });
        }
    }
    break :block declarations;
};

pub const LlvmIrRenderer = struct {
    arena: std.mem.Allocator,
    target_triple: []const u8,
    type_layouts: *TypeLayouts,
    function_signatures: *const FunctionSignatures,
    source_path_renderer: *const SourcePathRenderer,
    string_literal_renderer: *StringLiteralRenderer,
    equality_function_renderer: *EqualityFunctionRenderer,
    function_renderer: *FunctionRenderer,

    pub fn init(
        arena: std.mem.Allocator,
        target_triple: []const u8,
        type_layouts: *TypeLayouts,
        function_signatures: *const FunctionSignatures,
        source_path_renderer: *const SourcePathRenderer,
        string_literal_renderer: *StringLiteralRenderer,
        equality_function_renderer: *EqualityFunctionRenderer,
        function_renderer: *FunctionRenderer,
    ) @This() {
        return .{
            .arena = arena,
            .target_triple = target_triple,
            .type_layouts = type_layouts,
            .function_signatures = function_signatures,
            .source_path_renderer = source_path_renderer,
            .string_literal_renderer = string_literal_renderer,
            .equality_function_renderer = equality_function_renderer,
            .function_renderer = function_renderer,
        };
    }

    pub fn renderProgram(self: *@This(), lowered_program: *const program_lowering.LoweredProgram) ![]const u8 {
        var functions = std.ArrayList(u8).empty;
        try functions.appendSlice(self.arena, try self.renderEntryPoint(lowered_program.analyzed_program.main_function_symbol_id));
        for (lowered_program.functions) |*function| {
            try functions.append(self.arena, '\n');
            try functions.appendSlice(self.arena, try self.function_renderer.renderFunction(lowered_program, function));
        }
        // These have to come last, because rendering the other functions requests them.
        try self.equality_function_renderer.renderRequestedFunctions(&functions);

        return std.fmt.allocPrint(self.arena, "target triple = \"{s}\"\n\n{s}\n{s}{s}{s}\n{s}", .{
            self.target_triple,
            runtime_declarations,
            self.type_layouts.definitions.items,
            try self.source_path_renderer.renderConstants(),
            try self.string_literal_renderer.renderRequestedConstants(),
            functions.items,
        });
    }

    fn renderEntryPoint(self: *const @This(), main_function_symbol_id: symbols.SymbolId) ![]const u8 {
        return std.fmt.allocPrint(self.arena,
            \\define i32 @main() {{
            \\    call void @{s}()
            \\    ret i32 0
            \\}}
            \\
        , .{try self.function_signatures.getLlvmFunctionName(main_function_symbol_id)});
    }
};
