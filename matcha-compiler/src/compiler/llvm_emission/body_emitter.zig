const std = @import("std");
const ast = @import("ast");
const mir = @import("mir");
const runtime_symbols = @import("runtime_symbols");
const symbols = @import("symbols");
const typing = @import("typing");

const EqualityEmitter = @import("equality_emitter.zig").EqualityEmitter;
const FunctionWriter = @import("function_writer.zig").FunctionWriter;
const ProgramEmitter = @import("program_emitter.zig").ProgramEmitter;
const type_layouts_module = @import("type_layouts.zig");
const TypeLayouts = type_layouts_module.TypeLayouts;

/// Emits one MIR body as an LLVM function. Each local gets its own stack memory, and LLVM moves it into registers.
pub const BodyEmitter = struct {
    arena: std.mem.Allocator,
    program_emitter: *ProgramEmitter,
    program: *const mir.Program,
    body: *const mir.Body,
    type_layouts: *TypeLayouts,
    equality_emitter: *EqualityEmitter,
    writer: FunctionWriter,
    local_addresses: []const []const u8,

    pub fn init(program_emitter: *ProgramEmitter, body: *const mir.Body) !@This() {
        return .{
            .arena = program_emitter.arena,
            .program_emitter = program_emitter,
            .program = program_emitter.program,
            .body = body,
            .type_layouts = &program_emitter.type_layouts,
            .equality_emitter = &program_emitter.equality_emitter,
            .writer = FunctionWriter.init(program_emitter.arena),
            .local_addresses = try createLocalAddresses(program_emitter.arena, program_emitter.program, body),
        };
    }

    pub fn emitMain(self: *@This()) ![]const u8 {
        try self.emitStackAllocations();
        try self.emitBlocks(.main);
        return self.writer.render("i32 @main()");
    }

    pub fn emitFunction(self: *@This(), function_symbol_id: symbols.SymbolId) ![]const u8 {
        const return_type_id = self.program_emitter.getReturnTypeId(function_symbol_id);

        var parameter_list = std.ArrayList(u8).empty;
        if (self.type_layouts.getValueClass(return_type_id) == .aggregate) {
            try parameter_list.appendSlice(self.arena, "ptr %result");
        }
        for (self.body.locals, 0..) |local, index| {
            if (local != .parameter) break;
            const type_id = self.program.getLocalTypeId(self.body, @fromBackingInt(@intCast(index)));
            const address = self.local_addresses[index];
            switch (self.type_layouts.getValueClass(type_id)) {
                .empty => {},
                .scalar => {
                    const llvm_type = try self.type_layouts.getLlvmType(type_id);
                    if (parameter_list.items.len > 0) try parameter_list.appendSlice(self.arena, ", ");
                    try parameter_list.print(self.arena, "{s} %parameter.{d}", .{ llvm_type, index });
                    try self.writer.writeStackAllocation(address, llvm_type);
                    try self.writer.writeLine("store {s} %parameter.{d}, ptr {s}", .{ llvm_type, index, address });
                },
                // A parameter cannot be written, so the function reads the value of the caller directly.
                .aggregate => {
                    if (parameter_list.items.len > 0) try parameter_list.appendSlice(self.arena, ", ");
                    try parameter_list.print(self.arena, "ptr {s}", .{address});
                },
            }
        }

        try self.emitStackAllocations();
        try self.emitBlocks(.{ .function = return_type_id });
        return self.writer.render(try std.fmt.allocPrint(self.arena, "internal {s} @{s}({s})", .{
            try self.program_emitter.getLlvmReturnType(return_type_id),
            try self.program_emitter.getLlvmFunctionName(function_symbol_id),
            parameter_list.items,
        }));
    }

    const BodyKind = union(enum) {
        main,
        function: typing.TypeId,
    };

    fn createLocalAddresses(arena: std.mem.Allocator, program: *const mir.Program, body: *const mir.Body) ![]const []const u8 {
        const local_addresses = try arena.alloc([]const u8, body.locals.len);
        for (body.locals, local_addresses, 0..) |local, *address, index| {
            address.* = switch (local) {
                .parameter, .binding => |symbol_id| try std.fmt.allocPrint(arena, "%local.{d}.{s}", .{
                    index,
                    program.analyzed_program.resolved_program.symbol_table.getSymbol(symbol_id).name,
                }),
                .temporary => try std.fmt.allocPrint(arena, "%local.{d}", .{index}),
            };
        }
        return local_addresses;
    }

    fn emitStackAllocations(self: *@This()) !void {
        for (self.body.locals, self.local_addresses, 0..) |local, address, index| {
            if (local == .parameter) continue;
            const type_id = self.program.getLocalTypeId(self.body, @fromBackingInt(@intCast(index)));
            if (self.type_layouts.getValueClass(type_id) == .empty) continue;
            try self.writer.writeStackAllocation(address, try self.type_layouts.getLlvmType(type_id));
        }
    }

    fn emitBlocks(self: *@This(), body_kind: BodyKind) !void {
        try self.writer.writeLine("br label %block.0", .{});
        for (self.body.blocks, 0..) |*block, block_index| {
            try self.writer.writeLabel(try std.fmt.allocPrint(self.arena, "block.{d}", .{block_index}));
            for (block.instructions) |*instruction| {
                try self.emitInstruction(instruction);
            }
            try self.emitTerminator(block.terminator, body_kind);
        }
    }

    fn emitTerminator(self: *@This(), terminator: mir.Terminator, body_kind: BodyKind) !void {
        switch (terminator) {
            .jump => |target| try self.writer.writeLine("br label %block.{d}", .{@backingInt(target)}),
            .branch => |branch| try self.writer.writeLine("br i1 {s}, label %block.{d}, label %block.{d}", .{
                try self.emitScalarOperand(branch.condition),
                @backingInt(branch.then_block),
                @backingInt(branch.else_block),
            }),
            .@"return" => |value| switch (body_kind) {
                .main => try self.writer.writeLine("ret i32 0", .{}),
                .function => |return_type_id| switch (self.type_layouts.getValueClass(return_type_id)) {
                    .empty => try self.writer.writeLine("ret void", .{}),
                    .scalar => try self.writer.writeLine("ret {s} {s}", .{
                        try self.type_layouts.getLlvmType(return_type_id),
                        try self.emitScalarOperand(value),
                    }),
                    .aggregate => {
                        try self.emitStore(return_type_id, "%result", value);
                        try self.writer.writeLine("ret void", .{});
                    },
                },
            },
        }
    }

    fn emitInstruction(self: *@This(), instruction: *const mir.Instruction) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const type_id = self.program.getLocalTypeId(self.body, evaluate.into);
                const address = self.local_addresses[@backingInt(evaluate.into)];
                try self.emitValue(instruction.source_node, type_id, address, evaluate.value);
            },
            .store => |store| {
                const type_id = self.getPlaceTypeId(store.place);
                try self.emitStore(type_id, try self.emitPlaceAddress(store.place), store.value);
            },
            .check_index => |check_index| {
                const index = try self.emitScalarOperand(check_index.index);
                // A negative index is a very large unsigned number, so one comparison covers both ends.
                const is_out_of_bounds = try self.writer.writeValue("icmp uge i64 {s}, {d}", .{ index, check_index.length });
                try self.emitPanicWhen(
                    is_out_of_bounds,
                    runtime_symbols.runtime_panic_index_out_of_bounds_function_name,
                    instruction.source_node,
                    try std.fmt.allocPrint(self.arena, ", i64 {s}, i64 {d}", .{ index, check_index.length }),
                );
            },
        }
    }

    /// Computes a value and writes it to the address.
    fn emitValue(self: *@This(), source_node: *const ast.Node, type_id: typing.TypeId, address: []const u8, value: mir.Value) !void {
        switch (value) {
            .copy => |place| try self.emitCopy(type_id, address, try self.emitPlaceAddress(place)),
            .unary => |unary| {
                const operand = try self.emitScalarOperand(unary.operand);
                try self.emitScalarStore(type_id, address, switch (unary.operator) {
                    .negate => try self.writer.writeValue("sub i64 0, {s}", .{operand}),
                    .not => try self.writer.writeValue("xor i1 {s}, true", .{operand}),
                });
            },
            .binary => |binary| {
                const result = switch (binary.operation) {
                    .equal => try self.emitEquality(binary.left, binary.right),
                    .not_equal => try self.writer.writeValue("xor i1 {s}, true", .{try self.emitEquality(binary.left, binary.right)}),
                    else => |operation| try self.emitIntegerOperation(source_node, operation, binary.left, binary.right),
                };
                try self.emitScalarStore(type_id, address, result);
            },
            .structure => |structure| for (structure.field_values, 0..) |field_value, field_index| {
                const projection = mir.Projection{ .field = @intCast(field_index) };
                try self.emitPartStore(type_id, address, projection, field_value);
            },
            .array => |array| for (array.elements, 0..) |element, element_index| {
                const projection = mir.Projection{ .array_element = .{ .constant = .{ .integer = @intCast(element_index) } } };
                try self.emitPartStore(type_id, address, projection, element);
            },
            .union_case => |union_case| {
                try self.writer.writeLine("store i64 {d}, ptr {s}", .{ union_case.case_index, address });
                try self.emitPartStore(type_id, address, .{ .union_payload = union_case.case_index }, union_case.payload);
            },
            .union_case_index => |place| {
                const union_address = try self.emitPlaceAddress(place);
                try self.emitScalarStore(type_id, address, try self.writer.writeValue("load i64, ptr {s}", .{union_address}));
            },
            .call => |call| try self.emitCall(type_id, address, call.function_symbol_id, call.arguments),
        }
    }

    fn emitIntegerOperation(
        self: *@This(),
        source_node: *const ast.Node,
        operation: mir.BinaryOperation,
        left_operand: mir.Operand,
        right_operand: mir.Operand,
    ) ![]const u8 {
        const left = try self.emitScalarOperand(left_operand);
        const right = try self.emitScalarOperand(right_operand);
        const llvm_operation = switch (operation) {
            .add => "add",
            .subtract => "sub",
            .multiply => "mul",
            .less_than => "icmp slt",
            .less_than_or_equal => "icmp sle",
            .greater_than => "icmp sgt",
            .greater_than_or_equal => "icmp sge",
            .divide => {
                try self.emitZeroDivisorCheck(source_node, right);
                // The quotient of these two does not fit into an `int`, and `sdiv` is undefined for them.
                const is_minimum = try self.writer.writeValue("icmp eq i64 {s}, {d}", .{ left, std.math.minInt(i64) });
                const is_negative_one = try self.writer.writeValue("icmp eq i64 {s}, -1", .{right});
                const is_overflow = try self.writer.writeValue("and i1 {s}, {s}", .{ is_minimum, is_negative_one });
                try self.emitPanicWhen(is_overflow, runtime_symbols.runtime_panic_division_overflow_function_name, source_node, "");
                return self.writer.writeValue("sdiv i64 {s}, {s}", .{ left, right });
            },
            .remainder => {
                try self.emitZeroDivisorCheck(source_node, right);
                // `srem` is undefined for the smallest `int` and -1. A divisor of 1 always gives the same remainder as -1.
                const is_negative_one = try self.writer.writeValue("icmp eq i64 {s}, -1", .{right});
                const divisor = try self.writer.writeValue("select i1 {s}, i64 1, i64 {s}", .{ is_negative_one, right });
                return self.writer.writeValue("srem i64 {s}, {s}", .{ left, divisor });
            },
            .equal, .not_equal => unreachable,
        };
        return self.writer.writeValue("{s} i64 {s}, {s}", .{ llvm_operation, left, right });
    }

    fn emitZeroDivisorCheck(self: *@This(), source_node: *const ast.Node, divisor: []const u8) !void {
        const is_zero = try self.writer.writeValue("icmp eq i64 {s}, 0", .{divisor});
        try self.emitPanicWhen(is_zero, runtime_symbols.runtime_panic_division_by_zero_function_name, source_node, "");
    }

    fn emitEquality(self: *@This(), left: mir.Operand, right: mir.Operand) ![]const u8 {
        const type_id = self.getOperandTypeId(left);
        return switch (self.type_layouts.getValueClass(type_id)) {
            .empty => "true",
            .scalar => self.writer.writeValue("icmp eq {s} {s}, {s}", .{
                try self.type_layouts.getLlvmType(type_id),
                try self.emitScalarOperand(left),
                try self.emitScalarOperand(right),
            }),
            .aggregate => self.equality_emitter.writeComparison(
                &self.writer,
                type_id,
                self.getOperandAddress(left),
                self.getOperandAddress(right),
            ),
        };
    }

    fn emitCall(
        self: *@This(),
        return_type_id: typing.TypeId,
        result_address: []const u8,
        function_symbol_id: symbols.SymbolId,
        arguments: []const mir.Operand,
    ) !void {
        const return_class = self.type_layouts.getValueClass(return_type_id);
        var argument_list = std.ArrayList(u8).empty;
        if (return_class == .aggregate) {
            try argument_list.print(self.arena, "ptr {s}", .{result_address});
        }
        for (arguments) |argument| {
            const type_id = self.getOperandTypeId(argument);
            const argument_class = self.type_layouts.getValueClass(type_id);
            if (argument_class == .empty) continue;
            if (argument_list.items.len > 0) try argument_list.appendSlice(self.arena, ", ");
            if (argument_class == .scalar) {
                try argument_list.print(self.arena, "{s} {s}", .{
                    try self.type_layouts.getLlvmType(type_id),
                    try self.emitScalarOperand(argument),
                });
            } else {
                try argument_list.print(self.arena, "ptr {s}", .{self.getOperandAddress(argument)});
            }
        }

        const llvm_return_type = try self.program_emitter.getLlvmReturnType(return_type_id);
        const function_name = try self.program_emitter.getLlvmFunctionName(function_symbol_id);
        if (return_class == .scalar) {
            const result = try self.writer.writeValue("call {s} @{s}({s})", .{ llvm_return_type, function_name, argument_list.items });
            try self.emitScalarStore(return_type_id, result_address, result);
        } else {
            try self.writer.writeLine("call {s} @{s}({s})", .{ llvm_return_type, function_name, argument_list.items });
        }
    }

    /// Continues in a new LLVM block when the condition is false.
    fn emitPanicWhen(
        self: *@This(),
        condition: []const u8,
        panic_function_name: []const u8,
        source_node: *const ast.Node,
        extra_arguments: []const u8,
    ) !void {
        const panic_label = try self.writer.createLabel("panic");
        const continue_label = try self.writer.createLabel("continue");
        try self.writer.writeLine("br i1 {s}, label %{s}, label %{s}", .{ condition, panic_label, continue_label });

        const token = source_node.primaryToken();
        try self.writer.writeLabel(panic_label);
        try self.writer.writeLine("call void @{s}({s}, i64 {d}, i64 {d}{s})", .{
            panic_function_name,
            try self.program_emitter.getSourcePathArguments(token.module_id),
            token.line,
            token.column,
            extra_arguments,
        });
        try self.writer.writeLine("unreachable", .{});
        try self.writer.writeLabel(continue_label);
    }

    // # Memory

    fn emitPlaceAddress(self: *@This(), place: mir.Place) ![]const u8 {
        var type_id = self.program.getLocalTypeId(self.body, place.local_id);
        var address = self.local_addresses[@backingInt(place.local_id)];
        for (place.projections) |projection| {
            address = try self.emitProjection(type_id, address, projection);
            type_id = self.program.getProjectedTypeId(type_id, projection);
        }
        return address;
    }

    fn emitProjection(self: *@This(), type_id: typing.TypeId, address: []const u8, projection: mir.Projection) ![]const u8 {
        const llvm_type = try self.type_layouts.getLlvmType(type_id);
        return switch (projection) {
            .field => |field_index| self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i32 0, i32 {d}", .{ llvm_type, address, field_index }),
            .union_payload => self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i32 0, i32 {d}", .{ llvm_type, address, type_layouts_module.union_payload_field }),
            .array_element => |index| self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i64 0, i64 {s}", .{ llvm_type, address, try self.emitScalarOperand(index) }),
        };
    }

    fn emitPartStore(self: *@This(), type_id: typing.TypeId, address: []const u8, projection: mir.Projection, value: mir.Operand) !void {
        const part_type_id = self.program.getProjectedTypeId(type_id, projection);
        if (self.type_layouts.getValueClass(part_type_id) == .empty) return;
        try self.emitStore(part_type_id, try self.emitProjection(type_id, address, projection), value);
    }

    fn emitStore(self: *@This(), type_id: typing.TypeId, address: []const u8, value: mir.Operand) !void {
        switch (self.type_layouts.getValueClass(type_id)) {
            .empty => {},
            .scalar => try self.emitScalarStore(type_id, address, try self.emitScalarOperand(value)),
            .aggregate => try self.emitCopy(type_id, address, self.getOperandAddress(value)),
        }
    }

    fn emitCopy(self: *@This(), type_id: typing.TypeId, target_address: []const u8, source_address: []const u8) !void {
        switch (self.type_layouts.getValueClass(type_id)) {
            .empty => {},
            .scalar => {
                const value = try self.writer.writeValue("load {s}, ptr {s}", .{ try self.type_layouts.getLlvmType(type_id), source_address });
                try self.emitScalarStore(type_id, target_address, value);
            },
            .aggregate => try self.writer.writeLine("call void @llvm.memcpy.p0.p0.i64(ptr {s}, ptr {s}, i64 {d}, i1 false)", .{
                target_address,
                source_address,
                self.type_layouts.getSize(type_id),
            }),
        }
    }

    fn emitScalarStore(self: *@This(), type_id: typing.TypeId, address: []const u8, value: []const u8) !void {
        try self.writer.writeLine("store {s} {s}, ptr {s}", .{ try self.type_layouts.getLlvmType(type_id), value, address });
    }

    fn emitScalarOperand(self: *@This(), operand: mir.Operand) ![]const u8 {
        return switch (operand) {
            .local => |local_id| self.writer.writeValue("load {s}, ptr {s}", .{
                try self.type_layouts.getLlvmType(self.program.getLocalTypeId(self.body, local_id)),
                self.local_addresses[@backingInt(local_id)],
            }),
            .constant => |constant| switch (constant) {
                .integer => |integer| std.fmt.allocPrint(self.arena, "{d}", .{integer}),
                .boolean => |boolean| if (boolean) "true" else "false",
                .unit => unreachable,
            },
        };
    }

    /// Only a local can hold an aggregate, because the MIR has no constants of these types.
    fn getOperandAddress(self: *const @This(), operand: mir.Operand) []const u8 {
        return self.local_addresses[@backingInt(operand.local)];
    }

    fn getOperandTypeId(self: *const @This(), operand: mir.Operand) typing.TypeId {
        const type_store = &self.program.analyzed_program.type_store;
        return switch (operand) {
            .local => |local_id| self.program.getLocalTypeId(self.body, local_id),
            .constant => |constant| switch (constant) {
                .unit => type_store.unit_type_id,
                .integer => type_store.integer_type_id,
                .boolean => type_store.boolean_type_id,
            },
        };
    }

    fn getPlaceTypeId(self: *const @This(), place: mir.Place) typing.TypeId {
        var type_id = self.program.getLocalTypeId(self.body, place.local_id);
        for (place.projections) |projection| {
            type_id = self.program.getProjectedTypeId(type_id, projection);
        }
        return type_id;
    }
};
