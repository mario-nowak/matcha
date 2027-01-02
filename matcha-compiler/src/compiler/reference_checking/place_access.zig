const ast = @import("ast");

pub const PlaceAccess = enum {
    read,
    write,
    move,
    create_read_reference,
    create_write_reference,

    pub fn getRequiredReferenceAccess(self: @This()) ast.ReferenceAccess {
        return switch (self) {
            .read, .create_read_reference => .read,
            .write, .move, .create_write_reference => .write,
        };
    }
};
