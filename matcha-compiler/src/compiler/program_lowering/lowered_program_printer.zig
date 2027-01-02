const std = @import("std");
const symbols = @import("symbols");
const typing = @import("typing");

const lowered_program_module = @import("lowered_program.zig");
const FunctionControlFlowGraph = lowered_program_module.FunctionControlFlowGraph;
const LocalId = lowered_program_module.LocalId;
const Operand = lowered_program_module.Operand;
const Place = lowered_program_module.Place;
const LoweredProgram = lowered_program_module.LoweredProgram;

pub const LoweredProgramPrinter = struct {
    arena: std.mem.Allocator,
    lowered_program: *const LoweredProgram,
    output: std.ArrayList(u8),
    owner_name_by_function_symbol_id: std.AutoHashMap(symbols.SymbolId, []const u8),

    pub fn init(arena: std.mem.Allocator, lowered_program: *const LoweredProgram) !@This() {
        var owner_name_by_function_symbol_id = std.AutoHashMap(symbols.SymbolId, []const u8).init(arena);
        var symbol_iterator = lowered_program.analyzed_program.resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            const function_symbol_ids = switch (symbol.kind) {
                .structure => |structure| structure.function_symbol_ids,
                .@"union" => |union_information| union_information.function_symbol_ids,
                else => continue,
            };
            for (function_symbol_ids) |function_symbol_id| {
                try owner_name_by_function_symbol_id.put(function_symbol_id, symbol.name);
            }
        }

        return .{
            .arena = arena,
            .lowered_program = lowered_program,
            .output = .empty,
            .owner_name_by_function_symbol_id = owner_name_by_function_symbol_id,
        };
    }

    pub fn printProgram(self: *@This()) ![]const u8 {
        for (self.lowered_program.functions, 0..) |*function, index| {
            if (index > 0) try self.write("\n", .{});
            try self.write("function ", .{});
            try self.printFunctionName(function.symbol_id);
            try self.printSignature(function);
            try self.write("\n", .{});
            try self.printControlFlowGraph(&function.control_flow_graph);
        }

        return self.output.items;
    }

    fn printSignature(self: *@This(), function: *const lowered_program_module.LoweredFunction) !void {
        const function_type_id = self.lowered_program.analyzed_program.type_id_by_symbol_id.get(function.symbol_id).?;
        const function_type = self.lowered_program.analyzed_program.type_store.getType(function_type_id).function;
        try self.write("(", .{});
        for (function_type.parameter_type_ids, function.control_flow_graph.locals[0..function_type.parameter_type_ids.len], 0..) |type_id, parameter, index| {
            if (index > 0) try self.write(", ", .{});
            try self.write("{s}: ", .{self.getSymbol(parameter.parameter).name});
            try self.printType(type_id);
        }
        try self.write("): ", .{});
        try self.printType(function_type.return_type_id);
    }

    fn printControlFlowGraph(self: *@This(), control_flow_graph: *const FunctionControlFlowGraph) !void {
        const local_names = try self.createUniqueLocalNames(control_flow_graph);
        for (control_flow_graph.locals, local_names) |local, name| {
            switch (local) {
                .binding => |symbol_id| {
                    const keyword = switch (self.getSymbol(symbol_id).kind.binding.binding_mutability) {
                        .immutable => "val",
                        .mutable => "var",
                    };
                    try self.write("  {s} {s}: ", .{ keyword, name });
                    try self.printType(self.lowered_program.analyzed_program.type_id_by_symbol_id.get(symbol_id).?);
                    try self.write("\n", .{});
                },
                .parameter, .temporary => {},
            }
        }

        for (control_flow_graph.blocks, 0..) |*block, block_index| {
            try self.write("block{d}:\n", .{block_index});
            for (block.instructions) |*instruction| {
                try self.write("  ", .{});
                try self.printInstruction(control_flow_graph, local_names, instruction);
                try self.write("\n", .{});
            }
            try self.write("  ", .{});
            switch (block.terminator) {
                .jump => |target| try self.write("jump block{d}", .{@backingInt(target)}),
                .branch => |branch| {
                    try self.write("branch ", .{});
                    try self.printOperand(local_names, branch.condition);
                    try self.write(", block{d}, block{d}", .{ @backingInt(branch.then_block), @backingInt(branch.else_block) });
                },
                .@"unreachable" => try self.write("unreachable", .{}),
                .@"return" => |value| {
                    try self.write("return ", .{});
                    try self.printOperand(local_names, value);
                },
            }
            try self.write("\n", .{});
        }
    }

    fn createUniqueLocalNames(self: *@This(), control_flow_graph: *const FunctionControlFlowGraph) ![]const []const u8 {
        const local_names = try self.arena.alloc([]const u8, control_flow_graph.locals.len);
        var temporary_count: u32 = 0;
        var count_by_name = std.StringHashMap(u32).init(self.arena);
        for (control_flow_graph.locals, local_names) |local, *local_name| {
            switch (local) {
                .parameter, .binding => |symbol_id| {
                    const name = self.getSymbol(symbol_id).name;
                    const count = (count_by_name.get(name) orelse 0) + 1;
                    try count_by_name.put(name, count);
                    local_name.* = if (count == 1) name else try std.fmt.allocPrint(self.arena, "{s}#{d}", .{ name, count });
                },
                .temporary => {
                    local_name.* = try std.fmt.allocPrint(self.arena, "t{d}", .{temporary_count});
                    temporary_count += 1;
                },
            }
        }
        return local_names;
    }

    fn printInstruction(
        self: *@This(),
        control_flow_graph: *const FunctionControlFlowGraph,
        local_names: []const []const u8,
        instruction: *const lowered_program_module.Instruction,
    ) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                try self.write("{s} = ", .{local_names[@backingInt(evaluate.into_temporary)]});
                try self.printValue(control_flow_graph, local_names, evaluate.into_temporary, evaluate.value);
            },
            .store => |store| {
                try self.write("store ", .{});
                try self.printPlace(control_flow_graph, local_names, store.place);
                try self.write(", ", .{});
                try self.printOperand(local_names, store.value);
            },
            .check_index => |check_index| {
                try self.write("check_index ", .{});
                try self.printOperand(local_names, check_index.index);
                try self.write(", ", .{});
                try self.printOperand(local_names, check_index.length);
            },
            .end_referenced_binding => |local_id| try self.write("end {s}", .{local_names[@backingInt(local_id)]}),
            .check_range => |check_range| {
                try self.write("check_range ", .{});
                try self.printOperand(local_names, check_range.start);
                try self.write("..", .{});
                try self.printOperand(local_names, check_range.end);
                try self.write(", ", .{});
                try self.printOperand(local_names, check_range.length);
            },
        }
    }

    fn printValue(
        self: *@This(),
        control_flow_graph: *const FunctionControlFlowGraph,
        local_names: []const []const u8,
        into: LocalId,
        value: lowered_program_module.Value,
    ) !void {
        switch (value) {
            .copy => |place| {
                try self.write("copy ", .{});
                try self.printPlace(control_flow_graph, local_names, place);
            },
            .unary => |unary| {
                try self.write("{s} ", .{@tagName(unary.operator)});
                try self.printOperand(local_names, unary.operand);
            },
            .binary => |binary| {
                try self.write("{s} ", .{@tagName(binary.operation)});
                try self.printOperand(local_names, binary.left);
                try self.write(", ", .{});
                try self.printOperand(local_names, binary.right);
            },
            .structure => |structure| {
                try self.printType(self.lowered_program.getLocalTypeId(control_flow_graph, into));
                try self.printOperands(local_names, "(", structure.field_value_by_field_index, ")");
            },
            .array => |array| try self.printOperands(local_names, "[", array.elements, "]"),
            .union_case => |union_case| {
                const union_type_id = self.lowered_program.getLocalTypeId(control_flow_graph, into);
                try self.printType(union_type_id);
                try self.write(".{s}", .{self.getUnionCaseName(union_type_id, union_case.case_index)});
                try self.printOperands(local_names, "(", &.{union_case.payload}, ")");
            },
            .string_literal => |content| try self.write("\"{f}\"", .{std.zig.fmtString(content)}),
            .slice_length_of => |place| {
                try self.write("slice_length ", .{});
                try self.printPlace(control_flow_graph, local_names, place);
            },
            .reference_to => |place| {
                try self.write("reference ", .{});
                try self.printPlace(control_flow_graph, local_names, place);
            },
            .slice_part => |slice_part| {
                try self.write("part ", .{});
                try self.printPlace(control_flow_graph, local_names, slice_part.slice);
                try self.write("[", .{});
                try self.printOperand(local_names, slice_part.start);
                try self.write("..", .{});
                try self.printOperand(local_names, slice_part.end);
                try self.write("]", .{});
            },
            .active_union_case_index_of => |place| {
                try self.write("union_case_index ", .{});
                try self.printPlace(control_flow_graph, local_names, place);
            },
            .call => |call| {
                try self.write("call ", .{});
                try self.printFunctionName(call.function_symbol_id);
                try self.printOperands(local_names, "(", call.arguments, ")");
            },
        }
    }

    fn printPlace(self: *@This(), control_flow_graph: *const FunctionControlFlowGraph, local_names: []const []const u8, place: Place) !void {
        try self.write("{s}", .{local_names[@backingInt(place.local_id)]});
        var type_id = self.lowered_program.getLocalTypeId(control_flow_graph, place.local_id);
        for (place.projections) |projection| {
            switch (projection) {
                .field_index => |field_index| {
                    const structure_type = self.lowered_program.analyzed_program.type_store.getType(type_id).structure;
                    try self.write(".{s}", .{structure_type.fields[field_index].name});
                },
                .payload_case_index => |case_index| try self.write(".{s}", .{self.getUnionCaseName(type_id, case_index)}),
                .dereference => try self.write(".*", .{}),
                .element_index => |index| {
                    try self.write("[", .{});
                    try self.printOperand(local_names, index);
                    try self.write("]", .{});
                },
            }
            type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        }
    }

    fn printOperands(
        self: *@This(),
        local_names: []const []const u8,
        opening: []const u8,
        operands: []const Operand,
        closing: []const u8,
    ) !void {
        try self.write("{s}", .{opening});
        for (operands, 0..) |operand, index| {
            if (index > 0) try self.write(", ", .{});
            try self.printOperand(local_names, operand);
        }
        try self.write("{s}", .{closing});
    }

    fn printOperand(self: *@This(), local_names: []const []const u8, operand: Operand) !void {
        switch (operand) {
            .local => |local_id| try self.write("{s}", .{local_names[@backingInt(local_id)]}),
            .constant => |constant| switch (constant) {
                .unit => try self.write("unit", .{}),
                .integer => |integer| try self.write("{d}", .{integer.value}),
                .boolean => |boolean| try self.write("{}", .{boolean}),
            },
        }
    }

    fn printFunctionName(self: *@This(), function_symbol_id: symbols.SymbolId) !void {
        if (self.owner_name_by_function_symbol_id.get(function_symbol_id)) |owner_name| {
            try self.write("{s}.", .{owner_name});
        }
        try self.write("{s}", .{self.getSymbol(function_symbol_id).name});
    }

    fn printType(self: *@This(), type_id: typing.TypeId) !void {
        const analyzed_program = self.lowered_program.analyzed_program;
        const name = try analyzed_program.type_store.getType(type_id).name(
            &analyzed_program.type_store,
            &analyzed_program.resolved_program.symbol_table,
            self.arena,
        );
        try self.write("{s}", .{name});
    }

    fn getUnionCaseName(self: *const @This(), union_type_id: typing.TypeId, case_index: u32) []const u8 {
        const union_type = self.lowered_program.analyzed_program.type_store.getType(union_type_id).@"union";
        return self.getSymbol(union_type.symbol_id).kind.@"union".cases[case_index].name;
    }

    fn getSymbol(self: *const @This(), symbol_id: symbols.SymbolId) symbols.Symbol {
        return self.lowered_program.analyzed_program.resolved_program.symbol_table.getSymbol(symbol_id);
    }

    fn write(self: *@This(), comptime format: []const u8, arguments: anytype) !void {
        try self.output.print(self.arena, format, arguments);
    }
};
