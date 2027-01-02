const std = @import("std");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const ConflictingReference = @import("conflicting_reference.zig").ConflictingReference;
const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const InstructionInFunction = @import("instruction_in_function.zig").InstructionInFunction;
const PlaceAccess = @import("place_access.zig").PlaceAccess;
const PlacePath = @import("place_path.zig").PlacePath;
const printPlacePath = @import("place_path_printer.zig").printPlacePath;

pub const UnsafeReferenceUseReporter = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
        };
    }

    pub fn rejectConflictingPlaceAccess(
        self: *const @This(),
        instruction_in_function: *const InstructionInFunction,
        place_access: PlaceAccess,
        accessed_path: *const PlacePath,
        conflicting_reference: *const ConflictingReference,
        next_use: *const Instruction,
    ) CompileError {
        const function_to_check = instruction_in_function.function_to_check;
        const created_reference = &conflicting_reference.reference_target.created_reference;
        const path_to_target = &conflicting_reference.reference_target.path_to_target;
        const access_description = switch (place_access) {
            .read => "read",
            .write => "write to",
            .move => "move",
            .create_read_reference => "take a read reference to",
            .create_write_reference => "take a write reference to",
            .end => return self.rejectReferenceToEndedVariable(function_to_check, conflicting_reference, next_use),
        };
        const message = try std.fmt.allocPrint(self.arena, "cannot {s} {s} while a {s} reference to {s} is still in use", .{
            access_description,
            try self.describePath(function_to_check, accessed_path),
            @tagName(created_reference.access),
            if (path_to_target.equals(accessed_path)) "it" else try self.describePath(function_to_check, path_to_target),
        });
        try self.diagnostic_store.emitErrorFromTokenWithNotes(instruction_in_function.instruction.source_node.primaryToken(), message, &.{
            .fromToken(created_reference.created_by.source_node.primaryToken(), "the reference is created here"),
            .fromToken(next_use.source_node.primaryToken(), "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    fn rejectReferenceToEndedVariable(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        conflicting_reference: *const ConflictingReference,
        next_use: *const Instruction,
    ) CompileError {
        const reference_target = conflicting_reference.reference_target;
        const message = try std.fmt.allocPrint(self.arena, "the reference to {s} is used after the end of its block", .{
            try self.describePath(function_to_check, &reference_target.path_to_target),
        });
        try self.diagnostic_store.emitErrorFromTokenWithNotes(reference_target.created_reference.created_by.source_node.primaryToken(), message, &.{
            .fromToken(next_use.source_node.primaryToken(), "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    pub fn rejectUseOfMovedVariable(
        self: *const @This(),
        instruction_in_function: *const InstructionInFunction,
        moved_variable_id: LocalId,
        moved_by: *const Instruction,
    ) CompileError {
        const variable_name = instruction_in_function.function_to_check.getVariableName(moved_variable_id) orelse unreachable;
        const token_of_use = instruction_in_function.instruction.source_node.primaryToken();
        if (moved_by == instruction_in_function.instruction) {
            const message = try std.fmt.allocPrint(
                self.arena,
                "'{s}' was moved in an earlier round of the loop, '&{s}.*' would lend it instead",
                .{ variable_name, variable_name },
            );
            try self.diagnostic_store.emitErrorFromToken(token_of_use, message);
        } else {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved and cannot be used anymore", .{variable_name});
            const note_message = try std.fmt.allocPrint(self.arena, "it is moved here, '&{s}.*' would lend it instead", .{variable_name});
            try self.diagnostic_store.emitErrorFromTokenWithNotes(token_of_use, message, &.{
                .fromToken(moved_by.source_node.primaryToken(), note_message),
            });
        }
        return error.DiagnosticsEmitted;
    }

    fn describePath(self: *const @This(), function_to_check: *const FunctionToCheck, path: *const PlacePath) ![]const u8 {
        const path_text = try printPlacePath(self.arena, function_to_check, path) orelse return "this value";
        return std.fmt.allocPrint(self.arena, "'{s}'", .{path_text});
    }
};
