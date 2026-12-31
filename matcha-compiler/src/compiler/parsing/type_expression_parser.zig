const std = @import("std");
const lexing = @import("lexing");
const diagnostics = @import("diagnostics");
const CompileError = diagnostics.CompileError;
const type_expressions = @import("type_expressions");

pub const TypeExpressionParser = struct {
    lexer: *lexing.Lexer,
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(
        lexer: *lexing.Lexer,
        arena: std.mem.Allocator,
        diagnostic_store: *diagnostics.DiagnosticStore,
    ) @This() {
        return .{
            .lexer = lexer,
            .arena = arena,
            .diagnostic_store = diagnostic_store,
        };
    }

    pub fn parse(self: *@This()) CompileError!*type_expressions.TypeExpression {
        const token = try self.lexer.next();
        switch (token.kind) {
            .identifier => return self.allocateTypeExpression(.{ .named = .{ .name_token = token } }),
            .left_bracket => return self.parseBracketedTypeExpression(token),
            .asterisk, .ampersand => return self.allocateTypeExpression(.{ .reference = .{
                .sign_token = token,
                .access = if (token.kind == .asterisk) .read else .write,
                .target_type = try self.parse(),
            } }),
            else => {
                try self.diagnostic_store.emitErrorFromToken(token, "expected type annotation");
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn parseBracketedTypeExpression(self: *@This(), left_bracket_token: lexing.Token) CompileError!*type_expressions.TypeExpression {
        const length_token = try self.lexer.next();
        if (length_token.kind == .right_bracket) {
            return self.allocateTypeExpression(.{ .slice = .{
                .left_bracket_token = left_bracket_token,
                .right_bracket_token = length_token,
                .element_type = try self.parse(),
            } });
        }
        if (length_token.kind != .int_literal) {
            try self.diagnostic_store.emitErrorFromToken(length_token, "expected the length of an array type or ']' for a slice type");
            return error.DiagnosticsEmitted;
        }
        // The length of an array is an `i64` in Matcha code.
        if (length_token.kind.int_literal > std.math.maxInt(i64)) {
            try self.diagnostic_store.emitErrorFromToken(length_token, "the length of an array type is too large, the maximum is 9223372036854775807");
            return error.DiagnosticsEmitted;
        }
        const right_bracket_token = try self.lexer.next();
        if (right_bracket_token.kind != .right_bracket) {
            try self.diagnostic_store.emitErrorFromToken(right_bracket_token, "expected ']' after the length of the array type");
            return error.DiagnosticsEmitted;
        }

        return self.allocateTypeExpression(.{ .array = .{
            .left_bracket_token = left_bracket_token,
            .length_token = length_token,
            .right_bracket_token = right_bracket_token,
            .element_type = try self.parse(),
        } });
    }

    fn allocateTypeExpression(
        self: *@This(),
        type_expression: type_expressions.TypeExpression,
    ) !*type_expressions.TypeExpression {
        const allocated_type_expression = try self.arena.create(type_expressions.TypeExpression);
        allocated_type_expression.* = type_expression;

        return allocated_type_expression;
    }
};
