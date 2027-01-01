const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const program_lowering = @import("program_lowering");
const typing = @import("typing");
const CompileError = diagnostics.CompileError;

const IdSet = @import("id_set.zig").IdSet;
const instruction_effects = @import("instruction_effects.zig");
const place_path = @import("place_path.zig");
const PlacePath = place_path.PlacePath;
const Block = program_lowering.Block;
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

const LockId = u32;

const InstructionPosition = struct {
    block_index: u32,
    instruction_index: u32,
};

// A reference locks its target under every name that reaches the target. `path` is one of these names.
const Lock = struct {
    access: ast.ReferenceAccess,
    path: PlacePath,
    created_at: InstructionPosition,
};

// Every part is a possible fact: it holds on some way to this point. So where two ways meet, the state is the union of both.
const State = struct {
    locks_by_reference_index: []IdSet,
    // After `w = &y;`, the path `w.*` names another place. A lock under the old name does not count anymore.
    locks_with_valid_name: IdSet,
    moved_at_by_reference_index: []?InstructionPosition,

    fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        const locks_by_reference_index = try arena.alloc(IdSet, self.locks_by_reference_index.len);
        for (self.locks_by_reference_index, locks_by_reference_index) |*source, *target| target.* = try source.clone(arena);
        return .{
            .locks_by_reference_index = locks_by_reference_index,
            .locks_with_valid_name = try self.locks_with_valid_name.clone(arena),
            .moved_at_by_reference_index = try arena.dupe(?InstructionPosition, self.moved_at_by_reference_index),
        };
    }

    fn addAll(self: *@This(), arena: std.mem.Allocator, other: *const @This()) !bool {
        var has_changed = try self.locks_with_valid_name.addAll(arena, &other.locks_with_valid_name);
        for (self.locks_by_reference_index, other.locks_by_reference_index) |*target, *source| {
            if (try target.addAll(arena, source)) has_changed = true;
        }
        for (self.moved_at_by_reference_index, other.moved_at_by_reference_index) |*target, source| {
            if (target.* != null or source == null) continue;
            target.* = source;
            has_changed = true;
        }
        return has_changed;
    }
};

const Use = enum {
    read,
    write,
    move,
    take_read_reference,
    take_write_reference,

    fn getAccess(self: @This()) ast.ReferenceAccess {
        return switch (self) {
            .read, .take_read_reference => .read,
            .write, .move, .take_write_reference => .write,
        };
    }

    fn describe(self: @This()) []const u8 {
        return switch (self) {
            .read => "read",
            .write => "write to",
            .move => "move",
            .take_read_reference => "take a read reference to",
            .take_write_reference => "take a write reference to",
        };
    }
};

// The type checker already rejects a write to a `val` or through a `*T`, so those checks are missing here on purpose.
pub const ReferenceChecker = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,
    lowered_program: *const LoweredProgram,
    control_flow_graph: *const FunctionControlFlowGraph,
    reference_local_ids: []const LocalId,
    reference_index_by_local_index: []const ?u32,
    locks: std.ArrayList(Lock),
    read_local_ids: std.ArrayList(LocalId),

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
            .lowered_program = undefined,
            .control_flow_graph = undefined,
            .reference_local_ids = &.{},
            .reference_index_by_local_index = &.{},
            .locks = .empty,
            .read_local_ids = .empty,
        };
    }

    pub fn checkProgram(self: *@This(), lowered_program: *const LoweredProgram) CompileError!void {
        self.lowered_program = lowered_program;
        for (lowered_program.functions) |*function| {
            try self.checkFunction(&function.control_flow_graph);
        }
    }

    fn checkFunction(self: *@This(), control_flow_graph: *const FunctionControlFlowGraph) CompileError!void {
        self.control_flow_graph = control_flow_graph;
        self.locks = .empty;
        try self.collectReferenceLocals();
        if (self.reference_local_ids.len == 0) return;

        const used_after_by_block = try self.computeUsedReferencesAfterBlocks();
        const states = try self.computeStatesBeforeBlocks();
        for (control_flow_graph.blocks, 0..) |*block, block_index| {
            // A block that no state reaches cannot run.
            var state = states[block_index] orelse continue;
            const used_by_instruction = try self.computeUsedReferencesInBlock(block, &used_after_by_block[block_index]);
            for (block.instructions, used_by_instruction, 0..) |*instruction, *used_references, instruction_index| {
                const position = InstructionPosition{ .block_index = @intCast(block_index), .instruction_index = @intCast(instruction_index) };
                try self.checkInstruction(&state, instruction, position, used_references);
                try self.applyInstruction(&state, instruction, position);
            }
        }
    }

    fn collectReferenceLocals(self: *@This()) !void {
        const local_count = self.control_flow_graph.locals.len;
        const reference_index_by_local_index = try self.arena.alloc(?u32, local_count);
        var reference_local_ids = std.ArrayList(LocalId).empty;
        for (reference_index_by_local_index, 0..) |*reference_index, local_index| {
            const local_id: LocalId = @fromBackingInt(@intCast(local_index));
            const is_reference = self.getReferenceType(local_id) != null;
            reference_index.* = if (is_reference) @intCast(reference_local_ids.items.len) else null;
            if (is_reference) try reference_local_ids.append(self.arena, local_id);
        }
        self.reference_index_by_local_index = reference_index_by_local_index;
        self.reference_local_ids = reference_local_ids.items;
    }

    fn computeUsedReferencesAfterBlocks(self: *@This()) ![]IdSet {
        const blocks = self.control_flow_graph.blocks;
        const used_after_by_block = try self.arena.alloc(IdSet, blocks.len);
        @memset(used_after_by_block, .{});
        var has_changed = true;
        while (has_changed) {
            has_changed = false;
            var block_index = blocks.len;
            while (block_index > 0) {
                block_index -= 1;
                for (getSuccessors(&blocks[block_index]).items()) |successor| {
                    const used_before_successor = try self.computeUsedReferencesBeforeBlock(&blocks[successor], &used_after_by_block[successor]);
                    if (try used_after_by_block[block_index].addAll(self.arena, &used_before_successor)) has_changed = true;
                }
            }
        }
        return used_after_by_block;
    }

    fn computeUsedReferencesBeforeBlock(self: *@This(), block: *const Block, used_after: *const IdSet) !IdSet {
        var used_references = try used_after.clone(self.arena);
        var instruction_index = block.instructions.len;
        while (instruction_index > 0) {
            instruction_index -= 1;
            try self.stepBackOver(&used_references, &block.instructions[instruction_index]);
        }
        return used_references;
    }

    fn computeUsedReferencesInBlock(self: *@This(), block: *const Block, used_after: *const IdSet) ![]IdSet {
        const used_by_instruction = try self.arena.alloc(IdSet, block.instructions.len);
        var used_references = try used_after.clone(self.arena);
        var instruction_index = block.instructions.len;
        while (instruction_index > 0) {
            instruction_index -= 1;
            try self.stepBackOver(&used_references, &block.instructions[instruction_index]);
            used_by_instruction[instruction_index] = try used_references.clone(self.arena);
        }
        return used_by_instruction;
    }

    fn stepBackOver(self: *@This(), used_references: *IdSet, instruction: *const Instruction) !void {
        if (instruction_effects.getReplacedLocal(instruction)) |local_id| {
            if (self.getReferenceIndex(local_id)) |reference_index| used_references.remove(reference_index);
        }
        for (try self.getReadLocals(instruction)) |local_id| {
            if (self.getReferenceIndex(local_id)) |reference_index| try used_references.add(self.arena, reference_index);
        }
    }

    fn getReadLocals(self: *@This(), instruction: *const Instruction) ![]const LocalId {
        self.read_local_ids.clearRetainingCapacity();
        try instruction_effects.collectReadLocals(self.arena, &self.read_local_ids, instruction);
        return self.read_local_ids.items;
    }

    fn computeStatesBeforeBlocks(self: *@This()) ![]?State {
        const blocks = self.control_flow_graph.blocks;
        const states = try self.arena.alloc(?State, blocks.len);
        @memset(states, null);
        states[0] = try self.createEntryState();

        var pending_block_indexes = std.ArrayList(u32).empty;
        try pending_block_indexes.append(self.arena, 0);
        while (pending_block_indexes.pop()) |block_index| {
            var state = try states[block_index].?.clone(self.arena);
            for (blocks[block_index].instructions, 0..) |*instruction, instruction_index| {
                try self.applyInstruction(&state, instruction, .{ .block_index = block_index, .instruction_index = @intCast(instruction_index) });
            }
            for (getSuccessors(&blocks[block_index]).items()) |successor| {
                if (states[successor]) |*existing_state| {
                    if (!try existing_state.addAll(self.arena, &state)) continue;
                } else {
                    states[successor] = try state.clone(self.arena);
                }
                try pending_block_indexes.append(self.arena, successor);
            }
        }
        return states;
    }

    // The target of a parameter belongs to the caller. No other name in the function reaches it, so it needs no lock.
    fn createEntryState(self: *@This()) !State {
        const locks_by_reference_index = try self.arena.alloc(IdSet, self.reference_local_ids.len);
        @memset(locks_by_reference_index, .{});
        const moved_at_by_reference_index = try self.arena.alloc(?InstructionPosition, self.reference_local_ids.len);
        @memset(moved_at_by_reference_index, null);
        return .{
            .locks_by_reference_index = locks_by_reference_index,
            .locks_with_valid_name = .{},
            .moved_at_by_reference_index = moved_at_by_reference_index,
        };
    }

    fn applyInstruction(self: *@This(), state: *State, instruction: *const Instruction, position: InstructionPosition) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const locks = try self.applyValue(state, evaluate.value, evaluate.into_temporary, position);
                self.replaceLocal(state, evaluate.into_temporary, locks);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return;
                const locks: IdSet = switch (store.value) {
                    .local => |local_id| if (self.getReferenceIndex(local_id)) |reference_index| try state.locks_by_reference_index[reference_index].clone(self.arena) else .{},
                    .constant => .{},
                };
                self.replaceLocal(state, store.place.local_id, locks);
            },
            .end_binding => |local_id| self.replaceLocal(state, local_id, .{}),
            .check_index, .check_range => {},
        }
    }

    fn applyValue(self: *@This(), state: *State, value: program_lowering.Value, into_temporary: LocalId, position: InstructionPosition) !IdSet {
        switch (value) {
            .reference_to => |place| return self.createLocks(state, place, self.getReferenceType(into_temporary).?.access, position),
            .copy => |place| {
                if (place.projections.len > 0) return .{};
                const reference_index = self.getReferenceIndex(place.local_id) orelse return .{};
                const locks = try state.locks_by_reference_index[reference_index].clone(self.arena);
                if (self.getReferenceType(place.local_id).?.access == .write) {
                    state.locks_by_reference_index[reference_index] = .{};
                    state.moved_at_by_reference_index[reference_index] = position;
                }
                return locks;
            },
            else => return .{},
        }
    }

    fn replaceLocal(self: *@This(), state: *State, local_id: LocalId, new_locks: IdSet) void {
        var kept_locks = new_locks;
        for (self.locks.items, 0..) |*lock, lock_id| {
            if (!lock.path.isBehindReferenceIn(local_id)) continue;
            state.locks_with_valid_name.remove(@intCast(lock_id));
            // After `w = &w.*;`, the path `w.*` leads through the new reference itself.
            kept_locks.remove(@intCast(lock_id));
        }
        const reference_index = self.getReferenceIndex(local_id) orelse return;
        state.locks_by_reference_index[reference_index] = kept_locks;
        state.moved_at_by_reference_index[reference_index] = null;
    }

    fn createLocks(self: *@This(), state: *State, place: program_lowering.Place, access: ast.ReferenceAccess, position: InstructionPosition) !IdSet {
        var locks = IdSet{};
        // The elements of a slice are bytes of a literal, and nothing can write to them.
        if (self.leadsThroughSlice(place)) return locks;

        const path = try PlacePath.fromPlace(self.arena, place);
        const own_lock_id = try self.getOrCreateLock(.{ .access = access, .path = path, .created_at = position });
        try locks.add(self.arena, own_lock_id);
        try state.locks_with_valid_name.add(self.arena, own_lock_id);

        if (path.steps.len == 0 or path.steps[0] != .dereference) return locks;
        const reference_index = self.getReferenceIndex(path.root).?;
        const parent_locks = try state.locks_by_reference_index[reference_index].clone(self.arena);
        var parent_lock_ids = parent_locks.iterate();
        while (parent_lock_ids.next()) |parent_lock_id| {
            const parent_path = self.locks.items[parent_lock_id].path;
            const lock_id = try self.getOrCreateLock(.{
                .access = access,
                .path = try parent_path.append(self.arena, path.steps[1..]),
                .created_at = position,
            });
            try locks.add(self.arena, lock_id);
            if (state.locks_with_valid_name.contains(@intCast(parent_lock_id))) try state.locks_with_valid_name.add(self.arena, lock_id);
        }
        return locks;
    }

    fn getOrCreateLock(self: *@This(), lock: Lock) !LockId {
        for (self.locks.items, 0..) |*existing_lock, lock_id| {
            if (std.meta.eql(existing_lock.created_at, lock.created_at) and existing_lock.path.equals(&lock.path)) return @intCast(lock_id);
        }
        try self.locks.append(self.arena, lock);
        return @intCast(self.locks.items.len - 1);
    }

    fn checkInstruction(
        self: *@This(),
        state: *const State,
        instruction: *const Instruction,
        position: InstructionPosition,
        used_references: *const IdSet,
    ) CompileError!void {
        switch (instruction.kind) {
            .evaluate => |evaluate| switch (evaluate.value) {
                .copy => |place| {
                    const is_move = if (self.getPlaceReferenceType(place)) |reference_type| reference_type.access == .write else false;
                    try self.checkUse(state, instruction, position, used_references, place, if (is_move) .move else .read);
                },
                .active_union_case_index_of, .slice_length_of => |place| try self.checkUse(state, instruction, position, used_references, place, .read),
                .slice_part => |slice_part| try self.checkUse(state, instruction, position, used_references, slice_part.slice, .read),
                .reference_to => |place| try self.checkUse(state, instruction, position, used_references, place, switch (self.getReferenceType(evaluate.into_temporary).?.access) {
                    .read => .take_read_reference,
                    .write => .take_write_reference,
                }),
                .string_literal, .unary, .binary, .structure, .array, .union_case, .call => {},
            },
            .store => |store| try self.checkUse(state, instruction, position, used_references, store.place, .write),
            .end_binding => |local_id| try self.checkEndOfBinding(state, position, used_references, local_id),
            .check_index, .check_range => {},
        }
    }

    fn checkUse(
        self: *@This(),
        state: *const State,
        instruction: *const Instruction,
        position: InstructionPosition,
        used_references: *const IdSet,
        place: program_lowering.Place,
        use: Use,
    ) CompileError!void {
        const replaces_whole_local = use == .write and place.projections.len == 0;
        if (!replaces_whole_local) try self.rejectMovedReference(state, instruction, position, place.local_id);

        const path = try PlacePath.fromPlace(self.arena, place);
        const reach: place_path.Reach = if (use == .write) .memory_of_place else .memory_of_place_and_targets_of_its_references;
        var reference_indexes = used_references.iterate();
        while (reference_indexes.next()) |reference_index| {
            var lock_ids = state.locks_by_reference_index[reference_index].iterate();
            while (lock_ids.next()) |lock_id| {
                const lock = &self.locks.items[lock_id];
                if (!state.locks_with_valid_name.contains(@intCast(lock_id)) or !lock.path.isTouchedByAccessTo(&path, reach)) continue;
                if (use.getAccess() == .read and lock.access == .read) continue;

                const message = try std.fmt.allocPrint(self.arena, "cannot {s} {s} while a {s} reference to {s} is still in use", .{
                    use.describe(),
                    try self.describePath(&path),
                    @tagName(lock.access),
                    if (lock.path.equals(&path)) "it" else try self.describePath(&lock.path),
                });
                try self.diagnostic_store.emitErrorWithNotes(instruction.source_node.primaryToken(), message, &.{
                    .fromToken(self.getInstruction(lock.created_at).source_node.primaryToken(), "the reference is created here"),
                    .fromToken(try self.findNextReadToken(self.reference_local_ids[reference_index], position), "the reference is still used here"),
                });
                return error.DiagnosticsEmitted;
            }
        }
    }

    fn rejectMovedReference(self: *@This(), state: *const State, instruction: *const Instruction, position: InstructionPosition, local_id: LocalId) CompileError!void {
        const reference_index = self.getReferenceIndex(local_id) orelse return;
        const moved_at = state.moved_at_by_reference_index[reference_index] orelse return;
        const name = self.getBindingName(local_id) orelse unreachable;
        const token = instruction.source_node.primaryToken();
        if (std.meta.eql(moved_at, position)) {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved in an earlier round of the loop, '&{s}.*' would lend it instead", .{ name, name });
            try self.diagnostic_store.emitErrorFromToken(token, message);
        } else {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved and cannot be used anymore", .{name});
            const note = try std.fmt.allocPrint(self.arena, "it is moved here, '&{s}.*' would lend it instead", .{name});
            try self.diagnostic_store.emitErrorWithNotes(token, message, &.{
                .fromToken(self.getInstruction(moved_at).source_node.primaryToken(), note),
            });
        }
        return error.DiagnosticsEmitted;
    }

    fn checkEndOfBinding(self: *@This(), state: *const State, position: InstructionPosition, used_references: *const IdSet, local_id: LocalId) CompileError!void {
        const path = PlacePath{ .root = local_id, .steps = &.{} };
        var reference_indexes = used_references.iterate();
        while (reference_indexes.next()) |reference_index| {
            var lock_ids = state.locks_by_reference_index[reference_index].iterate();
            while (lock_ids.next()) |lock_id| {
                const lock = &self.locks.items[lock_id];
                if (!state.locks_with_valid_name.contains(@intCast(lock_id)) or !lock.path.isTouchedByAccessTo(&path, .memory_of_place)) continue;

                const message = try std.fmt.allocPrint(self.arena, "the reference to {s} is used after the end of its block", .{try self.describePath(&lock.path)});
                try self.diagnostic_store.emitErrorWithNotes(self.getInstruction(lock.created_at).source_node.primaryToken(), message, &.{
                    .fromToken(try self.findNextReadToken(self.reference_local_ids[reference_index], position), "the reference is still used here"),
                });
                return error.DiagnosticsEmitted;
            }
        }
    }

    fn findNextReadToken(self: *@This(), local_id: LocalId, start: InstructionPosition) !lexing.Token {
        const blocks = self.control_flow_graph.blocks;
        const is_visited = try self.arena.alloc(bool, blocks.len);
        @memset(is_visited, false);
        var pending_positions = std.ArrayList(InstructionPosition).empty;
        try pending_positions.append(self.arena, start);
        var next_position_index: usize = 0;
        next_position: while (next_position_index < pending_positions.items.len) : (next_position_index += 1) {
            const position = pending_positions.items[next_position_index];
            const block = &blocks[position.block_index];
            for (block.instructions[position.instruction_index..]) |*instruction| {
                if (std.mem.findScalar(LocalId, try self.getReadLocals(instruction), local_id) != null) return instruction.source_node.primaryToken();
                if (instruction_effects.getReplacedLocal(instruction) == local_id) continue :next_position;
            }
            for (getSuccessors(block).items()) |successor| {
                if (is_visited[successor]) continue;
                is_visited[successor] = true;
                try pending_positions.append(self.arena, .{ .block_index = successor, .instruction_index = 0 });
            }
        }
        unreachable;
    }

    fn describePath(self: *@This(), path: *const PlacePath) ![]const u8 {
        const type_store = &self.lowered_program.analyzed_program.type_store;
        var text = std.ArrayList(u8).empty;
        try text.appendSlice(self.arena, self.getBindingName(path.root) orelse return "this value");
        var type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, path.root);
        for (path.steps) |step| {
            const matcha_type = type_store.getType(type_id);
            switch (step) {
                .field => |field_index| {
                    const field = matcha_type.structure.fields[field_index];
                    try text.print(self.arena, ".{s}", .{field.name});
                    type_id = field.type_id;
                },
                .payload_case => |case_index| type_id = matcha_type.@"union".cases[case_index].type_id,
                .element => {
                    try text.appendSlice(self.arena, "[_]");
                    type_id = type_store.getElementTypeId(type_id).?;
                },
                .dereference => {
                    try text.appendSlice(self.arena, ".*");
                    type_id = matcha_type.reference.target_type_id;
                },
            }
        }
        return std.fmt.allocPrint(self.arena, "'{s}'", .{text.items});
    }

    fn getBindingName(self: *const @This(), local_id: LocalId) ?[]const u8 {
        const symbol_table = &self.lowered_program.analyzed_program.resolved_program.symbol_table;
        return switch (self.control_flow_graph.getLocal(local_id)) {
            .parameter, .binding => |symbol_id| symbol_table.getSymbol(symbol_id).name,
            .temporary => null,
        };
    }

    fn leadsThroughSlice(self: *const @This(), place: program_lowering.Place) bool {
        const type_store = &self.lowered_program.analyzed_program.type_store;
        var type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, place.local_id);
        for (place.projections) |projection| {
            if (projection == .element_index and type_store.getType(type_id) == .slice) return true;
            type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        }
        return false;
    }

    fn getPlaceReferenceType(self: *const @This(), place: program_lowering.Place) ?typing.ReferenceType {
        return if (place.projections.len == 0) self.getReferenceType(place.local_id) else null;
    }

    fn getReferenceType(self: *const @This(), local_id: LocalId) ?typing.ReferenceType {
        const type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, local_id);
        return switch (self.lowered_program.analyzed_program.type_store.getType(type_id)) {
            .reference => |reference_type| reference_type,
            else => null,
        };
    }

    fn getReferenceIndex(self: *const @This(), local_id: LocalId) ?u32 {
        return self.reference_index_by_local_index[@backingInt(local_id)];
    }

    fn getInstruction(self: *const @This(), position: InstructionPosition) *const Instruction {
        return &self.control_flow_graph.blocks[position.block_index].instructions[position.instruction_index];
    }
};

const Successors = struct {
    block_indexes: [2]u32 = undefined,
    count: usize = 0,

    fn items(self: *const @This()) []const u32 {
        return self.block_indexes[0..self.count];
    }
};

fn getSuccessors(block: *const Block) Successors {
    return switch (block.terminator) {
        .jump => |target| .{ .block_indexes = .{ @backingInt(target), undefined }, .count = 1 },
        .branch => |branch| .{ .block_indexes = .{ @backingInt(branch.then_block), @backingInt(branch.else_block) }, .count = 2 },
        .@"return", .@"unreachable" => .{},
    };
}
