const e2e = @import("helpers.zig");

test "structure construction member access and type functions work together" {
    const source =
        \\item { printInt } = import "builtin";
        \\item Point = structure {
        \\    x: int;
        \\    y: int;
        \\
        \\    item origin(): Point = .{
        \\        x = 0,
        \\        y = 0,
        \\    };
        \\
        \\    item movedBy(self: Point, other: Point): Point = .{
        \\        x = self.x + other.x,
        \\        y = self.y + other.y,
        \\    };
        \\};
        \\item main(): unit = {
        \\    val point = Point.origin().movedBy(Point { x = 3, y = 4 });
        \\    printInt(point.x);
        \\    printInt(point.y);
        \\};
    ;

    var result = try e2e.runSource("structures_type_functions.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "3\n4\n");
}

test "anonymous structure literals contextual typing and instance methods work together" {
    const source =
        \\item { printInt } = import "builtin";
        \\item Point = structure {
        \\    x: int;
        \\    y: int;
        \\
        \\    item inverted(self: Point): Point = .{ x = -self.x, y = -self.y };
        \\};
        \\item main(): unit = {
        \\    var point: Point = .{ x = 3, y = 4 };
        \\    point = point.inverted();
        \\    printInt(point.x);
        \\    printInt(point.y);
        \\};
    ;

    var result = try e2e.runSource("structures_instance_methods.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "-3\n-4\n");
}

test "invalid structure member access reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = Point { x = 1, y = 2 };
        \\    val z = point.z;
        \\};
    ;

    var result = try e2e.runSource("invalid_structure_member_access.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "type 'Point' has no member named 'z'");
}

test "anonymous structure literal without expected type reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = .{ x = 1, y = 2 };
        \\};
    ;

    var result = try e2e.runSource("anonymous_structure_literal_without_context.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "cannot infer the type of an anonymous structure literal without an expected type");
}

test "undefined structure reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val point = Point { x = 1, y = 2 };
        \\};
    ;

    var result = try e2e.runSource("undefined_structure.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "undefined structure 'Point'");
}

test "missing structure field reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = Point { x = 1 };
        \\};
    ;

    var result = try e2e.runSource("missing_structure_field.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "missing field 'y' in construction of 'Point'");
}

test "duplicate structure field reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = Point { x = 1, x = 2, y = 3 };
        \\};
    ;

    var result = try e2e.runSource("duplicate_structure_field.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "duplicate field 'x' in structure construction");
}

test "unknown structure field reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = Point { x = 1, z = 2, y = 3 };
        \\};
    ;

    var result = try e2e.runSource("unknown_structure_field.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "field 'z' does not exist on structure 'Point'");
}

test "wrong structure field type reports a semantic diagnostic" {
    const source =
        \\item Point = structure { x: int; y: int; };
        \\item main(): unit = {
        \\    val point = Point { x = true, y = 2 };
        \\};
    ;

    var result = try e2e.runSource("wrong_structure_field_type.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "field 'x' on structure 'Point' expects int, found boolean");
}

test "structure field and method name collision reports a semantic diagnostic" {
    const source =
        \\item User = structure {
        \\    name: int;
        \\    item name(): int = 1;
        \\};
    ;

    var result = try e2e.runSource("structure_field_method_collision.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "structure member 'name' is already declared in 'User'");
}

test "duplicate structure method names report a semantic diagnostic" {
    const source =
        \\item User = structure {
        \\    id: int;
        \\    item format(): int = 1;
        \\    item format(): int = 2;
        \\};
    ;

    var result = try e2e.runSource("duplicate_structure_method_names.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "structure member 'format' is already declared in 'User'");
}

test "structures can be compared" {
    const source =
        \\item { printInt } = import "builtin";
        \\item User = structure {
        \\    name: int;
        \\};
        \\item main(): unit = {
        \\    val user1: User = .{ name = 1 };
        \\    val user2: User = .{ name = 1 };
        \\    printInt(match {
        \\        user1 == user1 => 2,
        \\        else => 3,
        \\    });
        \\    printInt(match {
        \\        user1 != user1 => 3,
        \\        else => 2,
        \\    });
        \\    printInt(match {
        \\        user1 == user2 => 2,
        \\        else => 3,
        \\    });
        \\    printInt(match {
        \\        user1 != user2 => 3,
        \\        else => 2,
        \\    });
        \\};
    ;

    var result = try e2e.runSource("structure_comparison.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(
        &result,
        "2\n2\n2\n2\n",
    );
}

test "structures with only unit fields are always equal" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitOnly = structure { field: unit; };
        \\item main(): unit = {
        \\    val original = UnitOnly { field = unit };
        \\    val other = UnitOnly { field = unit };
        \\    val alias = original;
        \\    printInt(if alias == original { 1 } else { 0 });
        \\    printInt(if alias != original { 1 } else { 0 });
        \\    printInt(if original == other { 1 } else { 0 });
        \\    printInt(if original != other { 1 } else { 0 });
        \\};
    ;

    var result = try e2e.runSource("unit_only_structure_equality.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n0\n1\n0\n");
}

test "different structure types cannot be compared" {
    inline for (.{ "==", "!=" }) |operator| {
        const source =
            \\item First = structure { value: int; };
            \\item Second = structure { value: int; };
            \\item main(): unit = {
            \\    val first = First { value = 42 };
            \\    val second = Second { value = 42 };
            \\    val comparison = first
        ++ " " ++ operator ++ " second; };";

        var result = try e2e.runSource("different_structure_type_comparison.mt", source);
        defer result.deinit();

        try e2e.expectCompileDiagnostic(&result, "binary operator '" ++ operator ++ "' expects right operand of type First, found Second");
    }
}

test "structures can have no fields" {
    const source =
        \\item StructureWithoutFields = structure {};
        \\item main(): unit = {
        \\    val instance = StructureWithoutFields {};
        \\    val otherInstance: StructureWithoutFields = .{};
        \\};
    ;

    var result = try e2e.runSource("structure_without_fields.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "structures without fields can be compared" {
    const source =
        \\item { printInt } = import "builtin";
        \\item StructureWithoutFields = structure {};
        \\item main(): unit = {
        \\    val instance = StructureWithoutFields {};
        \\    val otherInstance = StructureWithoutFields {};
        \\    printInt(match {
        \\        instance == instance => 1,
        \\        else => 2,
        \\    });
        \\    printInt(match {
        \\        instance != instance => 2,
        \\        else => 1,
        \\    });
        \\    printInt(match {
        \\        instance == otherInstance => 1,
        \\        else => 2,
        \\    });
        \\    printInt(match {
        \\        instance != otherInstance => 2,
        \\        else => 1,
        \\    });
        \\};
    ;

    var result = try e2e.runSource("structure_without_fields.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(
        &result,
        "1\n1\n1\n1\n",
    );
}

test "structure literals assign fields by name regardless of initializer order" {
    const source =
        \\item { printInt } = import "builtin";
        \\item Point = structure {
        \\    x: int;
        \\    y: int;
        \\};
        \\item main(): unit = {
        \\    val named = Point { y = 2, x = 1 };
        \\    val anonymous: Point = .{ y = 4, x = 3 };
        \\    printInt(named.x);
        \\    printInt(named.y);
        \\    printInt(anonymous.x);
        \\    printInt(anonymous.y);
        \\};
    ;

    var result = try e2e.runSource("structures_field_order.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n3\n4\n");
}
