const e2e = @import("helpers.zig");

test "if statements, if expressions, and block results produce the expected values" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    var confirmed = 0;
        \\    if true {
        \\        confirmed = 1;
        \\    }
        \\    val score = if confirmed == 1 { 2 } else { 0 };
        \\    val total = {
        \\        val left = 3;
        \\        val right = 4;
        \\        left + right
        \\    };
        \\    printInt(confirmed);
        \\    printInt(score);
        \\    printInt(total);
        \\};
    ;

    var result = try e2e.runSource("control_flow_if_and_block.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n7\n");
}

test "while loops and headless loops update values until leave" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    var i = 0;
        \\    var sum = 0;
        \\    while i < 4 : i += 1 {
        \\        sum += i;
        \\    }
        \\    loop {
        \\        if sum >= 10 {
        \\            leave;
        \\        }
        \\        sum += 1;
        \\    }
        \\    printInt(sum);
        \\};
    ;

    var result = try e2e.runSource("control_flow_loops.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "10\n");
}

test "a function can end with a loop that only exits through return" {
    const source =
        \\item { printInt } = import "builtin";
        \\item firstAbove(numbers: [3]i64, limit: i64): i64 = {
        \\    var index = 0;
        \\    loop {
        \\        if numbers[index] > limit {
        \\            return numbers[index];
        \\        }
        \\        index += 1;
        \\    }
        \\};
        \\item main(): unit = {
        \\    printInt(firstAbove([1, 5, 9], 4));
        \\};
    ;

    var result = try e2e.runSource("loop_exits_through_return.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "5\n");
}

test "one-branch if without braces reports a parser diagnostic" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    if true printInt(1);
        \\};
    ;

    var result = try e2e.runSource("if_without_braces.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "expected '{' after if condition");
}

test "non-boolean if condition reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    if 1 { val x = 1; }
        \\};
    ;

    var result = try e2e.runSource("non_boolean_if_condition.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "if condition must be boolean, found i64");
}

test "non-boolean while condition reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    while 1 {
        \\        leave;
        \\    }
        \\};
    ;

    var result = try e2e.runSource("non_boolean_while_condition.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "while condition must be boolean, found i64");
}

test "an if-expression branch that returns from the function leaves the value to the other branch" {
    const source =
        \\item { printInt } = import "builtin";
        \\item clamp(number: i64): i64 = {
        \\    val doubled = if number > 100 {
        \\        return 100;
        \\    } else {
        \\        number * 2
        \\    };
        \\    return doubled;
        \\};
        \\item main(): unit = {
        \\    printInt(clamp(21));
        \\    printInt(clamp(101));
        \\};
    ;

    var result = try e2e.runSource("if_expression_returning_branch.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "42\n100\n");
}

test "mismatched if-expression branches report a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    val value = if true { 1 } else { false };
        \\};
    ;

    var result = try e2e.runSource("mismatched_if_expression_branches.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "if-expression branches must have the same type, found then: i64, else: boolean");
}

test "non-unit if-expression statement reports a semantic diagnostic" {
    const source =
        \\item main(): unit = {
        \\    if true { 1 } else { 2 };
        \\};
    ;

    var result = try e2e.runSource("non_unit_if_expression_statement.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "block cannot have a trailing expression in statement context");
}

test "continue outside loops reports a structural diagnostic" {
    const source =
        \\item main(): unit = {
        \\    if true {
        \\        continue;
        \\    }
        \\};
    ;

    var result = try e2e.runSource("continue_outside_loops.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "continue is only allowed inside loops");
}

test "leave outside loops reports a structural diagnostic" {
    const source =
        \\item main(): unit = {
        \\    if true {
        \\        leave;
        \\    }
        \\};
    ;

    var result = try e2e.runSource("leave_outside_loops.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "leave is only allowed inside loops");
}

pub const never_type = struct {
    pub const match_expressions = struct {
        test "takes the value from the other arms when an arm leaves or continues the loop" {
            const source =
                \\item { printInt } = import "builtin";
                \\item main(): unit = {
                \\    var count = 0;
                \\    loop {
                \\        count += 1;
                \\        val kept = match count {
                \\            2 => { continue; },
                \\            5 => { leave; },
                \\            else => count * 10,
                \\        };
                \\        printInt(kept);
                \\    }
                \\};
            ;

            var result = try e2e.runSource("match_arms_leave_or_continue.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "10\n30\n40\n");
        }
    };
};
