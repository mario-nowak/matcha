const e2e = @import("helpers.zig");

test "unary not on int reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val bad = not 1;
        \\};
    ;

    var result = try e2e.runSource("unary_not_on_int.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "unary operator 'not' is not supported for operand type int");
}

test "invalid compound assignment reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    var flag = true;
        \\    flag += 1;
        \\};
    ;

    var result = try e2e.runSource("invalid_compound_assignment.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "binary operator '+' is not supported for left operand type boolean");
}

test "unit values compare equal and never unequal" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    printInt(match {
        \\        unit == unit => 1,
        \\        else => 2,
        \\    });
        \\    printInt(match {
        \\        unit != unit => 3,
        \\        else => 4,
        \\    });
        \\};
    ;

    var result = try e2e.runSource("unit_equality.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n4\n");
}

test "unit comparison evaluates both operands" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val same = printInt(1) == printInt(2);
        \\};
    ;

    var result = try e2e.runSource("unit_equality_side_effects.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n");
}

test "compares a structure with an anonymous structure literal" {
    const source =
        \\item { printInt } = import "builtin";
        \\item Point = structure { x: int; };
        \\item main(): unit = {
        \\    val point = Point { x = 1 };
        \\    printInt(match {
        \\        point == .{ x = 1 } => 1,
        \\        else => 2,
        \\    });
        \\};
    ;

    var result = try e2e.runSource("structure_equality_anonymous_literal.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "and skips the right operand when the left operand is false" {
    const source =
        \\item { printInt } = import "builtin";
        \\item check(): boolean = {
        \\    printInt(1);
        \\    true
        \\};
        \\item main(): unit = {
        \\    val both = false and check();
        \\    printInt(2);
        \\};
    ;

    var result = try e2e.runSource("and_short_circuit.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "or skips the right operand when the left operand is true" {
    const source =
        \\item { printInt } = import "builtin";
        \\item check(): boolean = {
        \\    printInt(1);
        \\    true
        \\};
        \\item main(): unit = {
        \\    val either = true or check();
        \\    printInt(2);
        \\};
    ;

    var result = try e2e.runSource("or_short_circuit.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "and guards an array index with a bounds check" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val numbers = [1, 2];
        \\    val index = 5;
        \\    printInt(if index < numbers.length and numbers[index] == 1 { 1 } else { 2 });
        \\};
    ;

    var result = try e2e.runSource("and_guards_index.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "evaluates an or nested in the right operand of an and" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val left = true;
        \\    printInt(if left and (false or left) { 1 } else { 2 });
        \\};
    ;

    var result = try e2e.runSource("nested_and_or.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

pub const Matcha = struct {
    pub const run = struct {
        pub const integer_division = struct {
            test "divides integers toward zero" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    printInt(7 / 2);
                    \\    printInt(-7 / 2);
                    \\};
                ;

                var result = try e2e.runSource("integer_division.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "3\n-3\n");
            }

            test "reports a division by zero with its location" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    val divisor = 0;
                    \\    printInt(10 / divisor);
                    \\};
                ;

                var result = try e2e.runSource("division_by_zero.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "runtime error: division by zero\n  --> ");
                try e2e.expectContains(result.stderr, "/division_by_zero.mt:4:17\n");
            }

            test "reports an overflowing division with its location" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    val dividend = -9223372036854775807 - 1;
                    \\    val divisor = -1;
                    \\    printInt(dividend / divisor);
                    \\};
                ;

                var result = try e2e.runSource("division_overflow.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "runtime error: integer overflow in division\n  --> ");
                try e2e.expectContains(result.stderr, "/division_overflow.mt:5:23\n");
            }
        };

        pub const integer_remainder = struct {
            test "keeps the sign of the dividend" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    printInt(7 % 3);
                    \\    printInt(-7 % 3);
                    \\    printInt(7 % -3);
                    \\};
                ;

                var result = try e2e.runSource("integer_remainder.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "1\n-1\n1\n");
            }

            test "reports a remainder by zero with its location" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    val divisor = 0;
                    \\    printInt(10 % divisor);
                    \\};
                ;

                var result = try e2e.runSource("remainder_by_zero.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "runtime error: division by zero\n  --> ");
                try e2e.expectContains(result.stderr, "/remainder_by_zero.mt:4:17\n");
            }

            test "returns zero for the smallest integer and a divisor of negative one" {
                const source =
                    \\item { printInt } = import "builtin";
                    \\item main(): unit = {
                    \\    val dividend = -9223372036854775807 - 1;
                    \\    val divisor = -1;
                    \\    printInt(dividend % divisor);
                    \\};
                ;

                var result = try e2e.runSource("remainder_of_smallest_integer.mt", source);
                defer result.deinit();

                try e2e.expectSuccessOutput(&result, "0\n");
            }
        };
    };
};
