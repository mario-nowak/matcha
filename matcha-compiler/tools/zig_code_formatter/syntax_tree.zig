const std = @import("std");
const Ast = std.zig.Ast;

pub const NodeIndex = Ast.Node.Index;
pub const TokenIndex = Ast.TokenIndex;

pub const SyntaxTree = struct {
    arena: std.mem.Allocator,
    ast: Ast,

    pub fn parse(
        arena: std.mem.Allocator,
        source: [:0]const u8,
    ) !@This() {
        const ast = try Ast.parse(arena, source, .{});
        if (ast.errors.len > 0) {
            return error.InvalidZigCode;
        }

        return .{ .arena = arena, .ast = ast };
    }

    pub fn listNodes(self: *const @This()) ![]const NodeIndex {
        const nodes = try self.arena.alloc(NodeIndex, self.ast.nodes.len);
        for (nodes, 0..) |*node, node_index| {
            node.* = @fromBackingInt(@intCast(node_index));
        }

        return nodes;
    }

    pub fn listBlockStatements(
        self: *const @This(),
        node: NodeIndex,
    ) ![]const NodeIndex {
        var buffer: [2]NodeIndex = undefined;
        const statements = self.ast.blockStatements(&buffer, node) orelse {
            return &.{};
        };

        return self.arena.dupe(NodeIndex, statements);
    }

    pub fn isBlock(
        self: *const @This(),
        node: NodeIndex,
    ) bool {
        return switch (self.ast.nodeTag(node)) {
            .block,
            .block_semicolon,
            .block_two,
            .block_two_semicolon,
            => true,
            else => false,
        };
    }

    pub fn isExit(
        self: *const @This(),
        node: NodeIndex,
    ) bool {
        return switch (self.ast.nodeTag(node)) {
            .@"return",
            .@"break",
            .@"continue",
            => true,
            else => false,
        };
    }

    pub fn isStructureValueWithSeveralFields(
        self: *const @This(),
        node: NodeIndex,
    ) bool {
        var buffer: [2]NodeIndex = undefined;
        const structure_value = self.ast.fullStructInit(&buffer, node) orelse {
            return false;
        };

        return structure_value.ast.fields.len > 1;
    }

    pub fn hasTrailingComma(
        self: *const @This(),
        closing_token: TokenIndex,
    ) bool {
        return self.ast.tokenTag(closing_token - 1) == .comma;
    }

    pub fn getTokenStart(
        self: *const @This(),
        token: TokenIndex,
    ) usize {
        return self.ast.tokenStart(token);
    }

    pub fn getTokenEnd(
        self: *const @This(),
        token: TokenIndex,
    ) usize {
        return self.ast.tokenStart(token) + self.ast.tokenSlice(token).len;
    }

    pub fn isLineBreakAfter(
        self: *const @This(),
        token: TokenIndex,
    ) bool {
        const text_after_token = self.ast.source[self.getTokenEnd(token)..self.getTokenStart(token + 1)];

        return std.mem.findScalar(u8, text_after_token, '\n') != null;
    }

    pub fn findClosingParenthesis(
        self: *const @This(),
        opening_parenthesis: TokenIndex,
    ) TokenIndex {
        var open_parenthesis_count: usize = 1;
        var token = opening_parenthesis;
        while (open_parenthesis_count > 0) {
            token += 1;
            switch (self.ast.tokenTag(token)) {
                .l_paren => open_parenthesis_count += 1,
                .r_paren => open_parenthesis_count -= 1,
                else => {},
            }
        }

        return token;
    }
};
