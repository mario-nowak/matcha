const std = @import("std");
const e2e = @import("helpers.zig");

test "built-in printInt prints integers" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    printInt(42);
        \\};
    ;

    var result = try e2e.runSource("print_int.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "42\n");
}

test "expression-bodied functions can call each other" {
    const source =
        \\item { printInt } = import "builtin";
        \\item identity(value: i64): i64 = value;
        \\item double(value: i64): i64 = identity(value) * 2;
        \\item main(): unit = {
        \\    printInt(double(21));
        \\};
    ;

    var result = try e2e.runSource("functions_expression_bodies.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "42\n");
}

test "block-bodied functions can return computed values" {
    const source =
        \\item { printInt } = import "builtin";
        \\item sumTo(limit: i64): i64 = {
        \\    var i = 0;
        \\    var sum = 0;
        \\    while i <= limit : i += 1 {
        \\        sum += i;
        \\    }
        \\    return sum;
        \\};
        \\item main(): unit = {
        \\    printInt(sumTo(4));
        \\};
    ;

    var result = try e2e.runSource("functions_block_body.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "10\n");
}

test "block result that returns on every path terminates the function" {
    const source =
        \\item { printInt } = import "builtin";
        \\item classify(value: i64): i64 = {
        \\    val offset = 10;
        \\    if value > 0 { return offset + 1; } else { return offset - 1; }
        \\};
        \\item main(): unit = {
        \\    printInt(classify(5));
        \\    printInt(classify(-5));
        \\};
    ;

    var result = try e2e.runSource("functions_terminating_block_result.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "11\n9\n");
}

test "a function with a path that returns no value reports a diagnostic" {
    const source =
        \\item f(first: boolean): i64 = {
        \\    if first { return 1; }
        \\};
    ;

    var result = try e2e.runSource("function_fallthrough.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "not all control-flow paths in this function return a value");
}

test "function used as a value reports a diagnostic" {
    const source =
        \\item f(): i64 = 1;
        \\item main(): unit = {
        \\    val x = f;
        \\};
    ;

    var result = try e2e.runSource("function_as_value.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "functions can only be called; function values are not supported yet");
}

test "function selected by an if-expression cannot be called" {
    const source =
        \\item { printInt } = import "builtin";
        \\item f(): i64 = 1;
        \\item g(): i64 = 2;
        \\item main(): unit = {
        \\    printInt((if true { f } else { g })());
        \\};
    ;

    var result = try e2e.runSource("function_from_if_expression.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "functions can only be called; function values are not supported yet");
}

test "type name used as a value reports a diagnostic" {
    const source =
        \\item SomeStructure = structure {
        \\    field: i64;
        \\};
        \\item main(): unit = {
        \\    val x = SomeStructure;
        \\};
    ;

    var result = try e2e.runSource("type_name_as_value.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "'SomeStructure' is a type and cannot be used as a value");
}

pub const never_type = struct {
    pub const calls = struct {
        test "fits every type when a function returns never" {
            const source =
                \\item { printInt } = import "builtin";
                \\item stop(code: i64): never = {
                \\    loop { printInt(code / 0); }
                \\};
                \\item pick(value: i64): i64 = if value > 0 { value } else { stop(value) };
                \\item main(): unit = {
                \\    printInt(pick(5));
                \\    printInt(pick(-5));
                \\};
            ;

            var result = try e2e.runSource("never_function.mt", source);
            defer result.deinit();

            try std.testing.expectEqualStrings("5\n", result.stdout);
            try e2e.expectContains(result.stderr, "runtime error: division by zero\n");
            try std.testing.expectEqual(@as(u32, 1), result.exit_code);
        }
    };
};
