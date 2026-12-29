const std = @import("std");
const llvm_codegen = @import("llvm_codegen");
const mir = @import("mir");
const runtime_symbols = @import("runtime_symbols");
const sources = @import("sources");
const symbols = @import("symbols");
const typing = @import("typing");

const BodyEmitter = @import("body_emitter.zig").BodyEmitter;
const EqualityEmitter = @import("equality_emitter.zig").EqualityEmitter;
const TypeLayouts = @import("type_layouts.zig").TypeLayouts;
const ModuleNameLowerer = llvm_codegen.lowering.ModuleNameLowerer;

const runtime_declarations = std.fmt.comptimePrint(
    \\declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
    \\declare void @{s}(i64)
    \\declare void @{s}(ptr, i64, i64, i64, i64, i64)
    \\declare void @{s}(ptr, i64, i64, i64)
    \\declare void @{s}(ptr, i64, i64, i64)
    \\
, .{
    runtime_symbols.builtin_print_int_function_name,
    runtime_symbols.runtime_panic_index_out_of_bounds_function_name,
    runtime_symbols.runtime_panic_division_by_zero_function_name,
    runtime_symbols.runtime_panic_division_overflow_function_name,
});

/// Emits a MIR program as textual LLVM IR.
pub const ProgramEmitter = struct {
    arena: std.mem.Allocator,
    program: *const mir.Program,
    source_registry: *const sources.SourceRegistry,
    module_name_lowerer: *const ModuleNameLowerer,
    type_layouts: TypeLayouts,
    equality_emitter: EqualityEmitter,
    owner_symbol_id_by_function_symbol_id: std.AutoHashMap(symbols.SymbolId, symbols.SymbolId),

    /// `equality_emitter` points into the emitter, so the emitter must stay where it is.
    pub fn init(
        self: *@This(),
        arena: std.mem.Allocator,
        program: *const mir.Program,
        source_registry: *const sources.SourceRegistry,
        module_name_lowerer: *const ModuleNameLowerer,
    ) !void {
        self.* = .{
            .arena = arena,
            .program = program,
            .source_registry = source_registry,
            .module_name_lowerer = module_name_lowerer,
            .type_layouts = TypeLayouts.init(arena, program.analyzed_program, module_name_lowerer),
            .equality_emitter = EqualityEmitter.init(arena, &self.type_layouts),
            .owner_symbol_id_by_function_symbol_id = std.AutoHashMap(symbols.SymbolId, symbols.SymbolId).init(arena),
        };

        var symbol_iterator = program.analyzed_program.resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            switch (symbol.kind) {
                inline .structure, .@"union" => |type_information| for (type_information.function_symbol_ids) |function_symbol_id| {
                    try self.owner_symbol_id_by_function_symbol_id.put(function_symbol_id, symbol.id);
                },
                else => {},
            }
        }
    }

    pub fn emitProgram(self: *@This(), target_triple: []const u8) ![]const u8 {
        var functions = std.ArrayList(u8).empty;
        var main_emitter = try BodyEmitter.init(self, &self.program.main);
        try functions.appendSlice(self.arena, try main_emitter.emitMain());
        for (self.program.functions) |*function| {
            var body_emitter = try BodyEmitter.init(self, &function.body);
            try functions.append(self.arena, '\n');
            try functions.appendSlice(self.arena, try body_emitter.emitFunction(function.symbol_id));
        }
        try self.equality_emitter.emitFunctions(&functions);

        return std.fmt.allocPrint(self.arena, "target triple = \"{s}\"\n\n{s}\n{s}{s}\n{s}", .{
            target_triple,
            runtime_declarations,
            self.type_layouts.definitions.items,
            try self.renderSourcePaths(),
            functions.items,
        });
    }

    pub fn getReturnTypeId(self: *const @This(), function_symbol_id: symbols.SymbolId) typing.TypeId {
        const function_type_id = self.program.analyzed_program.type_id_by_symbol_id.get(function_symbol_id).?;
        return self.program.analyzed_program.type_store.getType(function_type_id).function.return_type_id;
    }

    pub fn getLlvmReturnType(self: *@This(), return_type_id: typing.TypeId) ![]const u8 {
        return switch (self.type_layouts.getValueClass(return_type_id)) {
            .scalar => self.type_layouts.getLlvmType(return_type_id),
            .empty, .aggregate => "void",
        };
    }

    pub fn getLlvmFunctionName(self: *const @This(), function_symbol_id: symbols.SymbolId) ![]const u8 {
        const symbol_table = &self.program.analyzed_program.resolved_program.symbol_table;
        const function_symbol = symbol_table.getSymbol(function_symbol_id);
        switch (function_symbol.kind.function.implementation_kind) {
            .user_defined => {},
            .builtin_print_int => return runtime_symbols.builtin_print_int_function_name,
            // The MIR builder rejects strings, and all other builtins take or return them.
            else => unreachable,
        }

        const module_name = try self.module_name_lowerer.lower(function_symbol.declared_at.?.module_id);
        const owner_symbol_id = self.owner_symbol_id_by_function_symbol_id.get(function_symbol_id) orelse
            return std.fmt.allocPrint(self.arena, "{s}.function.{s}", .{ module_name, function_symbol.name });
        const owner_symbol = symbol_table.getSymbol(owner_symbol_id);
        return std.fmt.allocPrint(self.arena, "{s}.{s}.{s}.function.{s}", .{
            module_name,
            @tagName(owner_symbol.kind),
            owner_symbol.name,
            function_symbol.name,
        });
    }

    /// The pointer and length that the panic functions of the runtime take for a source path.
    pub fn getSourcePathArguments(self: *const @This(), module_id: sources.ModuleId) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "ptr @matcha.source_path.{d}, i64 {d}", .{
            module_id,
            self.source_registry.get(module_id).path.len,
        });
    }

    fn renderSourcePaths(self: *const @This()) ![]const u8 {
        var source_paths = std.ArrayList(u8).empty;
        for (self.source_registry.source_files.items, 0..) |source_file, module_id| {
            try source_paths.print(self.arena, "@matcha.source_path.{d} = private unnamed_addr constant [{d} x i8] c\"", .{ module_id, source_file.path.len });
            for (source_file.path) |byte| {
                if (std.ascii.isPrint(byte) and byte != '\\' and byte != '"') {
                    try source_paths.append(self.arena, byte);
                } else {
                    try source_paths.print(self.arena, "\\{X:0>2}", .{byte});
                }
            }
            try source_paths.appendSlice(self.arena, "\"\n");
        }
        return source_paths.items;
    }
};
