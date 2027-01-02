const SourceEdit = @import("source_edits.zig").SourceEdit;
const SourceEdits = @import("source_edits.zig").SourceEdits;
const NodeIndex = @import("syntax_tree.zig").NodeIndex;
const SyntaxTree = @import("syntax_tree.zig").SyntaxTree;
const TokenIndex = @import("syntax_tree.zig").TokenIndex;

const max_parameter_count_on_one_line = 1;
const max_argument_count_on_one_line = 3;
const max_field_count_on_one_line = 3;
const max_switch_value_count_on_one_line = 2;

pub const TrailingCommaRule = struct {
    syntax_tree: *const SyntaxTree,
    source_edits: *SourceEdits,

    pub fn collectSourceEdits(self: *const @This()) !void {
        const ast = &self.syntax_tree.ast;
        for (try self.syntax_tree.listNodes()) |node| {
            var call_buffer: [1]NodeIndex = undefined;
            var structure_buffer: [2]NodeIndex = undefined;
            if (ast.nodeTag(node) == .fn_decl) {
                try self.splitParameters(ast.nodeData(node).node_and_node[0]);
            } else if (ast.fullCall(&call_buffer, node)) |call| {
                if (call.ast.params.len > max_argument_count_on_one_line) {
                    try self.addTrailingComma(ast.lastToken(node));
                }
            } else if (ast.fullStructInit(&structure_buffer, node)) |structure_value| {
                if (structure_value.ast.fields.len > max_field_count_on_one_line) {
                    try self.addTrailingComma(ast.lastToken(node));
                }
            } else if (ast.fullSwitchCase(node)) |switch_case| {
                if (switch_case.ast.values.len > max_switch_value_count_on_one_line) {
                    try self.addTrailingComma(switch_case.ast.arrow_token);
                }
            }
        }
    }

    fn splitParameters(
        self: *const @This(),
        function_signature: NodeIndex,
    ) !void {
        const ast = &self.syntax_tree.ast;
        var buffer: [1]NodeIndex = undefined;
        const signature = ast.fullFnProto(&buffer, function_signature).?;
        var parameter_count: usize = 0;
        var parameter_iterator = signature.iterate(ast);
        while (parameter_iterator.next()) |_| {
            parameter_count += 1;
        }
        const closing_parenthesis = self.syntax_tree.findClosingParenthesis(signature.lparen);
        const has_variable_arguments = ast.tokenTag(closing_parenthesis - 1) == .ellipsis3;
        if (parameter_count > max_parameter_count_on_one_line and !has_variable_arguments) {
            try self.addTrailingComma(closing_parenthesis);
        }
    }

    fn addTrailingComma(
        self: *const @This(),
        closing_token: TokenIndex,
    ) !void {
        if (self.syntax_tree.hasTrailingComma(closing_token)) {
            return;
        }

        const end_of_last_item = self.syntax_tree.getTokenEnd(closing_token - 1);
        try self.source_edits.addUnlessOverlapping(&.{SourceEdit.insert(end_of_last_item, ",")});
    }
};
