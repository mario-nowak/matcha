pub const IntegerType = enum {
    i8,
    i16,
    i32,
    i64,
    u8,
    u16,
    u32,
    u64,

    pub fn isSigned(self: @This()) bool {
        return switch (self) {
            .i8, .i16, .i32, .i64 => true,
            .u8, .u16, .u32, .u64 => false,
        };
    }

    pub fn getBitCount(self: @This()) u7 {
        return switch (self) {
            .i8, .u8 => 8,
            .i16, .u16 => 16,
            .i32, .u32 => 32,
            .i64, .u64 => 64,
        };
    }

    pub fn getMinimum(self: @This()) i128 {
        return if (self.isSigned()) -(@as(i128, 1) << (self.getBitCount() - 1)) else 0;
    }

    pub fn getMaximum(self: @This()) i128 {
        const value_bit_count = if (self.isSigned()) self.getBitCount() - 1 else self.getBitCount();
        return (@as(i128, 1) << value_bit_count) - 1;
    }

    pub fn canHold(self: @This(), value: i128) bool {
        return value >= self.getMinimum() and value <= self.getMaximum();
    }
};
