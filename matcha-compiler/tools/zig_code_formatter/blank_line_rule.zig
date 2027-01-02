const std = @import("std");
const SourceEdit = @import("source_edits.zig").SourceEdit;
const SourceEdits = @import("source_edits.zig").SourceEdits;
const NodeIndex = @import("syntax_tree.zig").NodeIndex;
const SyntaxTree = @import("syntax_tree.zig").SyntaxTree;

pub const BlankLineRule = struct {
    syntax_tree: *const SyntaxTree,
    source_edits: *SourceEdits,

    pub fn collectSourceEdits(self: *const @This()) !void {
        const ast = &self.syntax_tree.ast;
        for (try self.syntax_tree.listNodes()) |node| {
            if (ast.nodeTag(node) == .fn_decl) {
                const function_body = ast.nodeData(node).node_and_node[1];
                try self.separateFinalReturn(try self.syntax_tree.listBlockStatements(function_body));
            }
            try self.separateStatements(try self.syntax_tree.listBlockStatements(node));
        }
    }

    fn separateFinalReturn(
        self: *const @This(),
        statements: []const NodeIndex,
    ) !void {
        if (statements.len < 2) {
            return;
        }

        const last_statement = statements[statements.len - 1];
        if (self.syntax_tree.ast.nodeTag(last_statement) == .@"return") {
            try self.addBlankLineBetween(statements[statements.len - 2], last_statement);
        }
    }

    fn separateStatements(
        self: *const @This(),
        statements: []const NodeIndex,
    ) !void {
        if (statements.len < 2) {
            return;
        }

        for (statements[0 .. statements.len - 1], statements[1..], 0..) |statement, next_statement, statement_index| {
            const is_next_return = self.syntax_tree.ast.nodeTag(next_statement) == .@"return";
            const has_several_statements_before_return = is_next_return and statement_index > 0;
            if (has_several_statements_before_return or try self.isGuard(statement)) {
                try self.addBlankLineBetween(statement, next_statement);
            }
        }
    }

    fn isGuard(
        self: *const @This(),
        statement: NodeIndex,
    ) !bool {
        const if_statement = self.syntax_tree.ast.fullIf(statement) orelse {
            return false;
        };
        if (if_statement.ast.else_expr != .none) {
            return false;
        }

        const guarded_statements = try self.syntax_tree.listBlockStatements(if_statement.ast.then_expr);

        return guarded_statements.len > 0 and self.syntax_tree.isExit(guarded_statements[guarded_statements.len - 1]);
    }

    fn addBlankLineBetween(
        self: *const @This(),
        statement: NodeIndex,
        next_statement: NodeIndex,
    ) !void {
        const ast = &self.syntax_tree.ast;
        const last_token = ast.lastToken(statement);
        const has_semicolon = ast.tokenTag(last_token + 1) == .semicolon;
        const end_of_statement = self.syntax_tree.getTokenEnd(if (has_semicolon) last_token + 1 else last_token);
        const text_between = ast.source[end_of_statement..self.syntax_tree.getTokenStart(
            ast.firstToken(next_statement),
        )];
        if (std.mem.find(u8, text_between, "\n\n") != null) {
            return;
        }

        const line_break_offset = std.mem.findScalar(u8, text_between, '\n') orelse {
            return;
        };
        try self.source_edits.addUnlessOverlapping(&.{SourceEdit.insert(end_of_statement + line_break_offset, "\n")});
    }
};
