const lexing = @import("lexing");

pub const TypeExpression = union(enum) {
    named: NamedTypeExpression,
    array: ArrayTypeExpression,
    slice: SliceTypeExpression,
    reference: ReferenceTypeExpression,
};

pub const NamedTypeExpression = struct {
    name_token: lexing.Token,
};

pub const ReferenceAccess = enum {
    read,
    write,
};

pub const ReferenceTypeExpression = struct {
    sign_token: lexing.Token,
    access: ReferenceAccess,
    target_type: *TypeExpression,
};

pub const SliceTypeExpression = struct {
    left_bracket_token: lexing.Token,
    right_bracket_token: lexing.Token,
    element_type: *TypeExpression,
};

pub const ArrayTypeExpression = struct {
    left_bracket_token: lexing.Token,
    length_token: lexing.Token,
    right_bracket_token: lexing.Token,
    element_type: *TypeExpression,
};
