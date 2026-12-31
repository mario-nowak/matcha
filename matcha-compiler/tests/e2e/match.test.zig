const e2e = @import("helpers.zig");

test "subjectful and subjectless match expressions choose the right arm" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val yes_or_no = match true {
        \\        true => 1,
        \\        false => 2,
        \\    };
        \\    val sign = match {
        \\        3 > 0 => 3,
        \\        else => 4,
        \\    };
        \\    printInt(yes_or_no);
        \\    printInt(sign);
        \\};
    ;

    var result = try e2e.runSource("match_subjectful_and_subjectless.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n3\n");
}

test "integer matches use else arms when needed" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val level = match 2 {
        \\        1 => 1,
        \\        else => 2,
        \\    };
        \\    val tier = match 3 {
        \\        4 => 1,
        \\        3 => 2,
        \\        else => 3,
        \\    };
        \\    printInt(level);
        \\    printInt(tier);
        \\};
    ;

    var result = try e2e.runSource("match_integer.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n2\n");
}

test "negative integer arms match negative subjects" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val number = 0 - 1;
        \\    val name = match number {
        \\        1 => 1,
        \\        -1 => 2,
        \\        else => 3,
        \\    };
        \\    printInt(name);
        \\};
    ;

    var result = try e2e.runSource("match_negative_integer.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "match expressions can be used directly as function bodies" {
    const source =
        \\item { printInt } = import "builtin";
        \\item describe(flag: boolean): i64 = match flag {
        \\    true => 1,
        \\    false => 2,
        \\};
        \\item main(): unit = {
        \\    printInt(describe(true));
        \\};
    ;

    var result = try e2e.runSource("match_function_body.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "non-exhaustive boolean match reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val label = match true {
        \\        true => 1,
        \\    };
        \\};
    ;

    var result = try e2e.runSource("non_exhaustive_boolean_match.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "match expression is not exhaustive");
}

test "duplicate boolean match arm reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val label = match true {
        \\        true => 1,
        \\        true => 2,
        \\        false => 3,
        \\    };
        \\};
    ;

    var result = try e2e.runSource("duplicate_boolean_match_arm.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "duplicate 'true' match arm");
}

test "invalid integer match arm type reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val label = match 1 {
        \\        true => 1,
        \\        else => 2,
        \\    };
        \\};
    ;

    var result = try e2e.runSource("invalid_integer_match_arm_type.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "integer match arms must use integer or byte literals");
}

test "name match arm reports a parse diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val limit = 3;
        \\    val label = match 3 {
        \\        limit => 1,
        \\        else => 2,
        \\    };
        \\};
    ;

    var result = try e2e.runSource("name_match_arm.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "a pattern must be a literal or a case, use a subjectless match to compare against 'limit'");
}

test "statement-position match with non-unit arms reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    match true {
        \\        true => 1,
        \\        false => 0,
        \\    };
        \\};
    ;

    var result = try e2e.runSource("statement_position_match_non_unit.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "match expression used as a statement must evaluate to unit");
}

test "match arms that return from the function leave the value to the other arms" {
    const source =
        \\item { printInt } = import "builtin";
        \\item Result = union { Ok: i64, Error: i64 };
        \\item describe(result: Result): i64 = {
        \\    val value = match result {
        \\        .Error(message) => {
        \\            return 100 + message;
        \\        },
        \\        .Ok(value) => value,
        \\    };
        \\    return 200 + value;
        \\};
        \\item main(): unit = {
        \\    printInt(describe(.Ok(21)));
        \\    printInt(describe(.Error(3)));
        \\};
    ;

    var result = try e2e.runSource("match_returning_arms.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "221\n103\n");
}
