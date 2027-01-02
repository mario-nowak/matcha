const SourceEdit = @import("source_edits.zig").SourceEdit;
const SourceEdits = @import("source_edits.zig").SourceEdits;
const NodeIndex = @import("syntax_tree.zig").NodeIndex;
const SyntaxTree = @import("syntax_tree.zig").SyntaxTree;

const BodyContext = enum {
    statement,
    value,
};

pub const ControlFlowBraceRule = struct {
    syntax_tree: *const SyntaxTree,
    source_edits: *SourceEdits,

    pub fn collectSourceEdits(self: *const @This()) !void {
        const nodes = try self.syntax_tree.listNodes();
        for (nodes) |node| {
            for (try self.syntax_tree.listBlockStatements(node)) |statement| {
                try self.addBracesToStatement(statement);
            }
        }
        for (nodes) |node| {
            try self.addBracesToExitsInValue(node);
        }
    }

    fn addBracesToStatement(
        self: *const @This(),
        statement: NodeIndex,
    ) error{OutOfMemory}!void {
        const ast = &self.syntax_tree.ast;
        if (ast.fullIf(statement)) |if_statement| {
            try self.addBracesToBody(if_statement.ast.then_expr, .statement);
            if (if_statement.ast.else_expr.unwrap()) |else_body| {
                if (ast.fullIf(else_body) != null) {
                    try self.addBracesToStatement(else_body);
                } else {
                    try self.addBracesToBody(else_body, .statement);
                }
            }
        } else if (ast.fullWhile(statement)) |while_statement| {
            try self.addBracesToBody(while_statement.ast.then_expr, .statement);
        } else if (ast.fullFor(statement)) |for_statement| {
            try self.addBracesToBody(for_statement.ast.then_expr, .statement);
        } else if (ast.fullSwitch(statement)) |switch_statement| {
            for (switch_statement.ast.cases) |case| {
                try self.addBracesToSwitchCase(ast.fullSwitchCase(case).?.ast.target_expr);
            }
        } else if (ast.nodeTag(statement) == .@"defer") {
            const deferred_statement = ast.nodeData(statement).node;
            if (self.isConditionOrLoop(deferred_statement)) {
                try self.addBracesToBody(deferred_statement, .statement);
            }
        }
    }

    fn addBracesToSwitchCase(
        self: *const @This(),
        case_body: NodeIndex,
    ) !void {
        if (self.isConditionOrLoop(case_body)) {
            try self.addBracesToBody(case_body, .statement);
        } else {
            try self.addBracesToStatement(case_body);
        }
    }

    fn addBracesToExitsInValue(
        self: *const @This(),
        node: NodeIndex,
    ) !void {
        const ast = &self.syntax_tree.ast;
        switch (ast.nodeTag(node)) {
            .@"orelse", .@"catch" => {
                const fallback = ast.nodeData(node).node_and_node[1];
                try self.addBracesToExit(fallback);
            },
            .@"if", .if_simple => {
                const if_value = ast.fullIf(node).?;
                try self.addBracesToExit(if_value.ast.then_expr);
                if (if_value.ast.else_expr.unwrap()) |else_value| {
                    try self.addBracesToExit(else_value);
                }
            },
            else => {},
        }
    }

    fn addBracesToExit(
        self: *const @This(),
        node: NodeIndex,
    ) !void {
        if (self.syntax_tree.isExit(node)) {
            try self.addBracesToBody(node, .value);
        }
    }

    fn addBracesToBody(
        self: *const @This(),
        body: NodeIndex,
        body_context: BodyContext,
    ) !void {
        if (self.syntax_tree.isBlock(body)) {
            return;
        }

        const ast = &self.syntax_tree.ast;
        const token_before_body = ast.firstToken(body) - 1;
        const last_token_of_body = ast.lastToken(body);
        const token_after_body = last_token_of_body + 1;
        const opening_brace = SourceEdit.insert(self.syntax_tree.getTokenEnd(token_before_body), " {");
        const needs_semicolon = self.needsSemicolonAsStatement(body);
        const ends_with_semicolon = body_context == .statement and ast.tokenTag(token_after_body) == .semicolon;
        const closing_brace = if (ends_with_semicolon)
            SourceEdit{
                .start = self.syntax_tree.getTokenStart(token_after_body),
                .end = self.syntax_tree.getTokenEnd(token_after_body),
                .replacement = if (needs_semicolon) ";}" else "}",
            }
        else
            SourceEdit.insert(self.syntax_tree.getTokenEnd(last_token_of_body), if (needs_semicolon) ";}" else "}");
        try self.source_edits.addUnlessOverlapping(&.{ opening_brace, closing_brace });
    }

    fn isConditionOrLoop(
        self: *const @This(),
        node: NodeIndex,
    ) bool {
        const ast = &self.syntax_tree.ast;

        return ast.fullIf(node) != null or ast.fullWhile(node) != null or ast.fullFor(node) != null;
    }

    fn needsSemicolonAsStatement(
        self: *const @This(),
        node: NodeIndex,
    ) bool {
        const ast = &self.syntax_tree.ast;
        if (ast.fullIf(node)) |if_statement| {
            return self.needsSemicolonAsStatement(
                if_statement.ast.else_expr.unwrap() orelse if_statement.ast.then_expr,
            );
        }

        if (ast.fullWhile(node)) |while_statement| {
            return self.needsSemicolonAsStatement(
                while_statement.ast.else_expr.unwrap() orelse while_statement.ast.then_expr,
            );
        }

        if (ast.fullFor(node)) |for_statement| {
            return self.needsSemicolonAsStatement(
                for_statement.ast.else_expr.unwrap() orelse for_statement.ast.then_expr,
            );
        }

        return !self.syntax_tree.isBlock(node) and ast.fullSwitch(node) == null;
    }
};
