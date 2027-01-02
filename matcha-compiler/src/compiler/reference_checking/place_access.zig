const ast = @import("ast");

pub const PlaceAccess = enum {
    read,
    write,
    move,
    create_read_reference,
    create_write_reference,
    end,

    pub fn getRequiredReferenceAccess(self: @This()) ast.ReferenceAccess {
        return switch (self) {
            .read, .create_read_reference => .read,
            .write, .move, .create_write_reference, .end => .write,
        };
    }

    pub fn reachesTargetsOfReferencesInPlace(self: @This()) bool {
        return switch (self) {
            .write, .end => false,
            .read, .move, .create_read_reference, .create_write_reference => true,
        };
    }
};
