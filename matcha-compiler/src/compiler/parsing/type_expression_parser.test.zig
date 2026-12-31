const std = @import("std");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const parsing = @import("parsing");
const type_expressions = @import("type_expressions");

const ParsedTypeExpression = struct {
    arena: std.heap.ArenaAllocator,
    type_expression: *type_expressions.TypeExpression,

    fn deinit(self: *ParsedTypeExpression) void {
        self.arena.deinit();
    }
};

fn parseTypeExpression(source: []const u8) !ParsedTypeExpression {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    errdefer arena.deinit();

    const allocator = arena.allocator();
    const owned_source = try allocator.dupe(u8, source);

    var diagnostic_store = diagnostics.DiagnosticStore.init(allocator);

    var lexer = lexing.Lexer.init(owned_source, 0, allocator, &diagnostic_store);

    var parser = parsing.TypeExpressionParser.init(&lexer, allocator, &diagnostic_store);
    const type_expression = try parser.parse();

    return .{
        .arena = arena,
        .type_expression = type_expression,
    };
}

fn expectTypeExpressionDiagnostic(source: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();

    const allocator = arena.allocator();
    const owned_source = try allocator.dupe(u8, source);

    var diagnostic_store = diagnostics.DiagnosticStore.init(allocator);

    var lexer = lexing.Lexer.init(owned_source, 0, allocator, &diagnostic_store);

    var parser = parsing.TypeExpressionParser.init(&lexer, allocator, &diagnostic_store);

    try std.testing.expectError(error.DiagnosticsEmitted, parser.parse());
}

test "type expression parser parses named types" {
    const source = "i64";

    var parsed = try parseTypeExpression(source);
    defer parsed.deinit();

    switch (parsed.type_expression.*) {
        .named => |named_type_expression| try std.testing.expectEqualStrings("i64", named_type_expression.name_token.kind.identifier),
        else => return error.UnexpectedTypeExpressionKind,
    }
}

test "type expression parser parses nested array types" {
    const source = "[2][3]string";

    var parsed = try parseTypeExpression(source);
    defer parsed.deinit();

    switch (parsed.type_expression.*) {
        .array => |outer_array| switch (outer_array.element_type.*) {
            .array => |inner_array| switch (inner_array.element_type.*) {
                .named => |named_type_expression| try std.testing.expectEqualStrings("string", named_type_expression.name_token.kind.identifier),
                else => return error.UnexpectedTypeExpressionKind,
            },
            else => return error.UnexpectedTypeExpressionKind,
        },
        else => return error.UnexpectedTypeExpressionKind,
    }
}

test "type expression parser rejects missing right bracket" {
    const source = "[3i64";

    try expectTypeExpressionDiagnostic(source);
}

pub const TypeExpressionParser = struct {
    pub const parse = struct {
        pub const slices = struct {
            test "parses the element type of a slice" {
                const source = "[][3]u8";

                var parsed = try parseTypeExpression(source);
                defer parsed.deinit();

                switch (parsed.type_expression.*) {
                    .slice => |slice| try std.testing.expect(slice.element_type.* == .array),
                    else => return error.UnexpectedTypeExpressionKind,
                }
            }
        };

        pub const arrays = struct {
            test "rejects a length that does not fit an i64" {
                const source = "[9223372036854775808]i64";

                try expectTypeExpressionDiagnostic(source);
            }
        };
    };
};
