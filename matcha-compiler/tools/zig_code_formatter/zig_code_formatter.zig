const std = @import("std");
const BlankLineRule = @import("blank_line_rule.zig").BlankLineRule;
const ControlFlowBraceRule = @import("control_flow_brace_rule.zig").ControlFlowBraceRule;
const LongLineRule = @import("long_line_rule.zig").LongLineRule;
const SourceEdits = @import("source_edits.zig").SourceEdits;
const SourceLines = @import("source_lines.zig").SourceLines;
const SyntaxTree = @import("syntax_tree.zig").SyntaxTree;
const TrailingCommaRule = @import("trailing_comma_rule.zig").TrailingCommaRule;

const max_round_count = 100;

pub const ZigCodeFormatter = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    pub fn formatSource(
        self: *const @This(),
        source: [:0]const u8,
    ) ![:0]const u8 {
        var formatted_source = try self.applyZigLayout(source);
        for (0..max_round_count) |_| {
            const source_edits = try self.findSourceEdits(formatted_source);
            if (source_edits.isEmpty()) {
                return formatted_source;
            }

            formatted_source = try self.applyZigLayout(try source_edits.applyTo(formatted_source));
        }

        return error.RulesContradictEachOther;
    }

    pub fn listLineNumbersToSplitByHand(
        self: *const @This(),
        formatted_source: []const u8,
    ) ![]const usize {
        const source_lines = try SourceLines.init(self.arena, formatted_source);
        var line_numbers = std.ArrayList(usize).empty;
        for (0..source_lines.line_starts.len) |line_index| {
            if (source_lines.isTooLongWithoutTextAndComments(line_index)) {
                try line_numbers.append(self.arena, line_index + 1);
            }
        }

        return line_numbers.items;
    }

    fn findSourceEdits(
        self: *const @This(),
        source: [:0]const u8,
    ) !SourceEdits {
        const syntax_tree = try SyntaxTree.parse(self.arena, source);
        var source_edits = SourceEdits.init(self.arena);
        const control_flow_brace_rule = ControlFlowBraceRule{
            .syntax_tree = &syntax_tree,
            .source_edits = &source_edits,
        };
        const trailing_comma_rule = TrailingCommaRule{ .syntax_tree = &syntax_tree, .source_edits = &source_edits };
        const blank_line_rule = BlankLineRule{ .syntax_tree = &syntax_tree, .source_edits = &source_edits };
        const long_line_rule = LongLineRule{ .syntax_tree = &syntax_tree, .source_edits = &source_edits };

        try control_flow_brace_rule.collectSourceEdits();
        try trailing_comma_rule.collectSourceEdits();
        try blank_line_rule.collectSourceEdits();
        const are_other_rules_fulfilled = source_edits.isEmpty();
        if (are_other_rules_fulfilled) {
            try long_line_rule.collectSourceEdits();
        }

        return source_edits;
    }

    fn applyZigLayout(
        self: *const @This(),
        source: [:0]const u8,
    ) ![:0]const u8 {
        const syntax_tree = try SyntaxTree.parse(self.arena, source);

        return self.arena.dupeSentinel(u8, try syntax_tree.ast.renderAlloc(self.arena), 0);
    }
};
