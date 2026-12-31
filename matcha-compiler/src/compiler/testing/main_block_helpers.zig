const std = @import("std");
const ast = @import("ast");

pub fn getMainBlock(module: *const ast.Module) *const ast.Block {
    for (module.items) |*item| {
        const item_definition = &item.kind.item_definition;
        switch (item_definition.declared_names) {
            .single => |name_token| if (std.mem.eql(u8, name_token.kind.identifier, "main")) {
                return &item_definition.definition.function.body_expression.kind.block;
            },
            .destructuring => {},
        }
    }
    unreachable;
}
