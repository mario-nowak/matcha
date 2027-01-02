const std = @import("std");
const SourceEdit = @import("source_edits.zig").SourceEdit;
const SourceEdits = @import("source_edits.zig").SourceEdits;
const SourceLines = @import("source_lines.zig").SourceLines;
const NodeIndex = @import("syntax_tree.zig").NodeIndex;
const SyntaxTree = @import("syntax_tree.zig").SyntaxTree;
const TokenIndex = @import("syntax_tree.zig").TokenIndex;

const LineSplit = struct {
    is_last_resort: bool = false,
    node_start: usize,
    node_end: usize,
    source_edits: []const SourceEdit,

    fn isBetterThan(
        self: *const @This(),
        other: *const @This(),
    ) bool {
        if (self.is_last_resort != other.is_last_resort) {
            return other.is_last_resort;
        }

        if (self.node_start != other.node_start) {
            return self.node_start < other.node_start;
        }

        return self.node_end > other.node_end;
    }
};

pub const LongLineRule = struct {
    syntax_tree: *const SyntaxTree,
    source_edits: *SourceEdits,

    pub fn collectSourceEdits(self: *const @This()) !void {
        const arena = self.syntax_tree.arena;
        const source_lines = try SourceLines.init(arena, self.syntax_tree.ast.source);
        const best_split_by_line_index = try arena.alloc(?LineSplit, source_lines.line_starts.len);
        @memset(best_split_by_line_index, null);
        for (try self.syntax_tree.listNodes()) |node| {
            const line_split = try self.findLineSplit(node) orelse {
                continue;
            };
            const line_index = source_lines.getLineIndex(line_split.source_edits[0].start);
            if (!source_lines.isTooLong(line_index)) {
                continue;
            }

            const best_line_split = &best_split_by_line_index[line_index];
            if (best_line_split.* == null or line_split.isBetterThan(&best_line_split.*.?)) {
                best_line_split.* = line_split;
            }
        }
        for (best_split_by_line_index) |best_line_split| {
            if (best_line_split) |line_split| {
                try self.source_edits.addUnlessOverlapping(line_split.source_edits);
            }
        }
    }

    fn findLineSplit(
        self: *const @This(),
        node: NodeIndex,
    ) error{OutOfMemory}!?LineSplit {
        const ast = &self.syntax_tree.ast;
        if (node == .root) {
            return null;
        }

        var call_buffer: [1]NodeIndex = undefined;
        var value_buffer: [2]NodeIndex = undefined;
        if (ast.fullCall(&call_buffer, node)) |call| {
            return self.splitCall(node, call.ast.lparen, call.ast.params);
        }

        if (ast.fullStructInit(&value_buffer, node)) |structure_value| {
            return self.splitItems(node, structure_value.ast.lbrace, structure_value.ast.fields);
        }

        if (ast.fullArrayInit(&value_buffer, node)) |array_value| {
            return self.splitItems(node, array_value.ast.lbrace, array_value.ast.elements);
        }

        return switch (ast.nodeTag(node)) {
            .@"if" => self.splitIfValue(node),
            .bool_and, .bool_or => self.splitCondition(node),
            else => null,
        };
    }

    fn splitCall(
        self: *const @This(),
        call: NodeIndex,
        opening_token: TokenIndex,
        arguments: []const NodeIndex,
    ) !?LineSplit {
        if (arguments.len > 1) {
            const last_argument = arguments[arguments.len - 1];
            if (self.syntax_tree.isStructureValueWithSeveralFields(last_argument)) {
                const split_of_last_argument = try self.findLineSplit(last_argument);
                if (split_of_last_argument) |line_split| {
                    return .{
                        .node_start = self.getStart(call),
                        .node_end = self.getEnd(call),
                        .source_edits = line_split.source_edits,
                    };
                }
            }
        }

        return self.splitItems(call, opening_token, arguments);
    }

    fn splitItems(
        self: *const @This(),
        node: NodeIndex,
        opening_token: TokenIndex,
        items: []const NodeIndex,
    ) !?LineSplit {
        const ast = &self.syntax_tree.ast;
        const closing_token = ast.lastToken(node);
        if (items.len == 0 or self.syntax_tree.hasTrailingComma(closing_token)) {
            return null;
        }

        var source_edits = std.ArrayList(SourceEdit).empty;
        try source_edits.append(self.syntax_tree.arena, .insert(self.syntax_tree.getTokenEnd(opening_token), "\n"));
        for (items[0 .. items.len - 1]) |item| {
            const comma = ast.lastToken(item) + 1;
            try source_edits.append(self.syntax_tree.arena, .insert(self.syntax_tree.getTokenEnd(comma), "\n"));
        }
        try source_edits.append(
            self.syntax_tree.arena,
            .insert(self.syntax_tree.getTokenEnd(closing_token - 1), ",\n"),
        );

        return .{
            .is_last_resort = items.len == 1,
            .node_start = self.getStart(node),
            .node_end = self.getEnd(node),
            .source_edits = source_edits.items,
        };
    }

    fn splitIfValue(
        self: *const @This(),
        node: NodeIndex,
    ) !?LineSplit {
        const ast = &self.syntax_tree.ast;
        const if_value = ast.fullIf(node).?;
        const then_value = if_value.ast.then_expr;
        const else_value = if_value.ast.else_expr.unwrap().?;
        const token_before_then_value = ast.firstToken(then_value) - 1;
        if (self.syntax_tree.isBlock(then_value) or self.syntax_tree.isLineBreakAfter(token_before_then_value)) {
            return null;
        }

        var source_edits = std.ArrayList(SourceEdit).empty;
        try source_edits.append(
            self.syntax_tree.arena,
            .insert(self.syntax_tree.getTokenEnd(token_before_then_value), "\n"),
        );
        try source_edits.append(
            self.syntax_tree.arena,
            .insert(self.syntax_tree.getTokenEnd(if_value.else_token - 1), "\n"),
        );
        if (ast.fullIf(else_value) == null) {
            try source_edits.append(
                self.syntax_tree.arena,
                .insert(self.syntax_tree.getTokenEnd(ast.firstToken(else_value) - 1), "\n"),
            );
        }

        return .{
            .node_start = self.getStart(node),
            .node_end = self.getEnd(node),
            .source_edits = source_edits.items,
        };
    }

    fn splitCondition(
        self: *const @This(),
        node: NodeIndex,
    ) !?LineSplit {
        const ast = &self.syntax_tree.ast;
        var source_edits = std.ArrayList(SourceEdit).empty;
        try self.collectOperatorLineBreaks(node, ast.nodeTag(node), &source_edits);
        if (source_edits.items.len == 0) {
            return null;
        }

        return .{
            .node_start = self.getStart(node),
            .node_end = self.getEnd(node),
            .source_edits = source_edits.items,
        };
    }

    fn collectOperatorLineBreaks(
        self: *const @This(),
        node: NodeIndex,
        operator: std.zig.Ast.Node.Tag,
        source_edits: *std.ArrayList(SourceEdit),
    ) !void {
        const ast = &self.syntax_tree.ast;
        if (ast.nodeTag(node) != operator) {
            return;
        }

        const left_operand, const right_operand = ast.nodeData(node).node_and_node;
        try self.collectOperatorLineBreaks(left_operand, operator, source_edits);
        const operator_token = ast.nodeMainToken(node);
        if (!self.syntax_tree.isLineBreakAfter(operator_token)) {
            try source_edits.append(
                self.syntax_tree.arena,
                .insert(self.syntax_tree.getTokenEnd(operator_token), "\n"),
            );
        }
        try self.collectOperatorLineBreaks(right_operand, operator, source_edits);
    }

    fn getStart(
        self: *const @This(),
        node: NodeIndex,
    ) usize {
        return self.syntax_tree.getTokenStart(self.syntax_tree.ast.firstToken(node));
    }

    fn getEnd(
        self: *const @This(),
        node: NodeIndex,
    ) usize {
        return self.syntax_tree.getTokenEnd(self.syntax_tree.ast.lastToken(node));
    }
};
