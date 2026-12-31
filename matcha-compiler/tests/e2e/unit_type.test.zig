const e2e = @import("helpers.zig");

test "the unit literal can be assigned to variables" {
    const source =
        \\item main(): unit = {
        \\    val unit_variable: unit = unit;
        \\};
    ;

    var result = try e2e.runSource("unit_literal_assignment.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "variables with unit type can be reassigned and values are evaluated" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    var value: unit = unit;
        \\    value = printInt(1);
        \\};
    ;

    var result = try e2e.runSource("unit_variable_reassignment.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "the unit literal can be returned from functions" {
    const source =
        \\item { printInt } = import "builtin";
        \\item printHelloWorld(): unit = {
        \\    printInt(1);
        \\    return unit;
        \\};
        \\item main(): unit = {
        \\    var result: unit = printHelloWorld();
        \\};
    ;

    var result = try e2e.runSource("unit_literal_return.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "unit return values in a function are evaluated" {
    const source =
        \\item { printInt } = import "builtin";
        \\item printHelloWorld(): unit = {
        \\    return printInt(1);
        \\};
        \\item main(): unit = {
        \\    printHelloWorld();
        \\};
    ;

    var result = try e2e.runSource("unit_literal_return.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "a function that returns unit can be called without using its return value" {
    const source =
        \\item { printInt } = import "builtin";
        \\item printHelloWorld(): unit = {
        \\    printInt(1);
        \\    return unit;
        \\};
        \\item main(): unit = {
        \\    printHelloWorld();
        \\};
    ;

    var result = try e2e.runSource("unit_literal_return.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "a block that evaluates to unit can be used as an expression" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val x = {
        \\        printInt(1);
        \\    };
        \\};
    ;

    var result = try e2e.runSource("unit_literal_block.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "if expressions can evaluate to unit" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val then_result: unit = if true {
        \\        printInt(1);
        \\    } else {
        \\        printInt(2);
        \\    };
        \\    val else_result: unit = if false {
        \\        printInt(3);
        \\    } else {
        \\        printInt(4);
        \\    };
        \\};
    ;

    var result = try e2e.runSource("unit_if_expression.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n4\n");
}

test "match expressions can evaluate to unit" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val true_result: unit = match true {
        \\        true => printInt(1),
        \\        false => printInt(2),
        \\    };
        \\    val false_result: unit = match false {
        \\        true => printInt(3),
        \\        false => printInt(4),
        \\    };
        \\};
    ;

    var result = try e2e.runSource("unit_match_expression.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n4\n");
}

test "an array can be constructed with unit elements" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [unit, unit, unit];
        \\    printInt(unit_array.length);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "3\n");
}

test "an array of unit elements can be accessed" {
    const source =
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [unit, unit, unit];
        \\    val first_element: unit = unit_array[0];
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "accessing an array of unit element out of bounds results in a panic" {
    const source =
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [unit, unit, unit];
        \\    val first_element: unit = unit_array[3];
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectCompileDiagnostic(&result, "runtime error: array index out of bounds\n  --> ");
    try e2e.expectContains(result.stderr, "/unit_literal_array.mt:3:41\n  index 3 is out of bounds for length 3\n");
}

test "the values of an array of unit elements are evaluated" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [
        \\        printInt(1),
        \\        printInt(1),
        \\        printInt(1)
        \\    ];
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n1\n1\n");
}

test "an array of unit elements can be iterated over" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [unit, unit, unit];
        \\    for element in unit_array {
        \\        printInt(1);
        \\    }
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n1\n1\n");
}

test "an element of an array of unit elements can be assigned to" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    var unit_array: [3]unit = [unit, unit, unit];
        \\    unit_array[1] = printInt(1);
        \\    printInt(unit_array.length);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n3\n");
}

test "assigning to an element of an array of unit elements out of bounds results in a panic" {
    const source =
        \\item main(): unit = {
        \\    var unit_array: [3]unit = [unit, unit, unit];
        \\    unit_array[3] = unit;
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectRuntimeError(&result, "runtime error: array index out of bounds");
}

test "the elements of an array of unit elements can be used in a for-in loop" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val unit_array: [3]unit = [unit, unit, unit];
        \\    for element in unit_array {
        \\        val x: unit = element;
        \\        printInt(1);
        \\    }
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n1\n1\n");
}

test "an array of unit elements can be passed to and returned from functions" {
    const source =
        \\item { printInt } = import "builtin";
        \\item makeArray(): [2]unit = {
        \\    return [unit, unit];
        \\};
        \\item countOf(array: [2]unit): i64 = {
        \\    return array.length;
        \\};
        \\item main(): unit = {
        \\    printInt(countOf(makeArray()));
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "an array of arrays of unit elements can be constructed and accessed" {
    const source =
        \\item { printInt } = import "builtin";
        \\item main(): unit = {
        \\    val nested: [3][2]unit = [[unit, unit], [unit, unit], [unit, unit]];
        \\    printInt(nested[1].length);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "2\n");
}

test "fields of structures can be of unit type" {
    const source =
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item main(): unit = {
        \\    val instance: UnitStruct = .{ field = unit };
        \\};
    ;

    var result = try e2e.runSource("unit_literal_struct.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "structures with only unit type fields can have functions" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\
        \\    item printSomething(self: UnitStruct, something: i64): unit = {
        \\        printInt(something);
        \\    };
        \\};
        \\item main(): unit = {
        \\    val instance: UnitStruct = .{ field = unit };
        \\    instance.printSomething(1);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_struct.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "structures with only unit type fields can have type functions" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\
        \\    item printSomething(something: i64): unit = {
        \\        printInt(something);
        \\    };
        \\};
        \\item main(): unit = {
        \\    UnitStruct.printSomething(1);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_struct.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "functions can have parameters with types that don't have any runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\
        \\    item printSomething(self: UnitStruct, something: i64): unit = {
        \\        printInt(something);
        \\    };
        \\};
        \\item functionAcceptingUnitStruct(message: i64, unit_struct: UnitStruct, additional_message: i64): unit = {
        \\    unit_struct.printSomething(message);
        \\    printInt(additional_message);
        \\};
        \\item main(): unit = {
        \\    val instance: UnitStruct = .{ field = unit };
        \\    functionAcceptingUnitStruct(1, instance, 2);
        \\};
    ;

    var result = try e2e.runSource("unit_literal_struct.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n");
}

test "structures can have fields with unit type and fields of other types" {
    const source =
        \\item MixedUnitStruct = structure {
        \\    field: unit;
        \\    other_field: i64;
        \\};
        \\item main(): unit = {
        \\    val instance: MixedUnitStruct = .{ field = unit, other_field = 42 };
        \\};
    ;

    var result = try e2e.runSource("unit_literal_struct.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "represented structure fields after erased fields can be read" {
    const source =
        \\item { printInt } = import "builtin";
        \\item MixedUnitStruct = structure {
        \\    erased: unit;
        \\    value: i64;
        \\};
        \\item main(): unit = {
        \\    val instance: MixedUnitStruct = .{ erased = unit, value = 42 };
        \\    printInt(instance.value);
        \\};
    ;

    var result = try e2e.runSource("unit_structure_field_read.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "42\n");
}

test "represented structure fields after erased fields can be assigned" {
    const source =
        \\item { printInt } = import "builtin";
        \\item MixedUnitStruct = structure {
        \\    erased: unit;
        \\    value: i64;
        \\};
        \\item main(): unit = {
        \\    var instance: MixedUnitStruct = .{ erased = unit, value = 42 };
        \\    instance.value = 43;
        \\    printInt(instance.value);
        \\};
    ;

    var result = try e2e.runSource("unit_structure_field_assignment.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "43\n");
}

test "erased structure fields can be read" {
    const source =
        \\item MixedUnitStruct = structure {
        \\    erased: unit;
        \\    value: i64;
        \\};
        \\item main(): unit = {
        \\    val instance: MixedUnitStruct = .{ erased = unit, value = 42 };
        \\    val erased: unit = instance.erased;
        \\};
    ;

    var result = try e2e.runSource("erased_structure_field_read.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "");
}

test "erased structure fields can be assigned and values are evaluated" {
    const source =
        \\item { printInt } = import "builtin";
        \\item MixedUnitStruct = structure {
        \\    erased: unit;
        \\    value: i64;
        \\};
        \\item main(): unit = {
        \\    var instance: MixedUnitStruct = .{ erased = unit, value = 42 };
        \\    instance.erased = printInt(1);
        \\    printInt(instance.value);
        \\};
    ;

    var result = try e2e.runSource("erased_structure_field_assignment.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n42\n");
}

test "represented fields separated by an erased field use compact runtime indices" {
    const source =
        \\item { printInt } = import "builtin";
        \\item MixedUnitStruct = structure {
        \\    first: i64;
        \\    erased: unit;
        \\    second: i64;
        \\};
        \\item main(): unit = {
        \\    val instance: MixedUnitStruct = .{ first = 41, erased = unit, second = 42 };
        \\    printInt(instance.first);
        \\    printInt(instance.second);
        \\};
    ;

    var result = try e2e.runSource("interleaved_unit_structure_fields.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "41\n42\n");
}

test "functions can return structures without runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item makeUnitStruct(): UnitStruct = .{
        \\    field = printInt(1),
        \\};
        \\item main(): unit = {
        \\    val instance: UnitStruct = makeUnitStruct();
        \\};
    ;

    var result = try e2e.runSource("unit_structure_return.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n");
}

test "arrays can contain structures without runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item main(): unit = {
        \\    val instances: [2]UnitStruct = [UnitStruct { field = unit }, UnitStruct { field = printInt(1) }];
        \\    val first: UnitStruct = instances[0];
        \\    printInt(instances.length);
        \\};
    ;

    var result = try e2e.runSource("unit_structure_array.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n");
}

test "multiple erased function arguments are evaluated in order" {
    const source =
        \\item { printInt } = import "builtin";
        \\item selectValue(first: unit, value: i64, second: unit): i64 = {
        \\    return value;
        \\};
        \\item main(): unit = {
        \\    printInt(selectValue(
        \\        printInt(1),
        \\        42,
        \\        printInt(2)
        \\    ));
        \\};
    ;

    var result = try e2e.runSource("erased_function_argument_order.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n42\n");
}

test "structure fields can be constructed out of definition order when fields are erased" {
    const source =
        \\item { printInt } = import "builtin";
        \\item MixedUnitStruct = structure {
        \\    first: i64;
        \\    erased: unit;
        \\    second: i64;
        \\};
        \\item main(): unit = {
        \\    val instance: MixedUnitStruct = .{
        \\        second = 42,
        \\        erased = unit,
        \\        first = 41,
        \\    };
        \\    printInt(instance.first);
        \\    printInt(instance.second);
        \\};
    ;

    var result = try e2e.runSource("reordered_unit_structure_fields.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "41\n42\n");
}

test "if expressions can return structures without runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item makeUnitStruct(message: i64): UnitStruct = .{
        \\    field = printInt(message),
        \\};
        \\item main(): unit = {
        \\    val then_result: UnitStruct = if true {
        \\        makeUnitStruct(1)
        \\    } else {
        \\        makeUnitStruct(2)
        \\    };
        \\    val else_result: UnitStruct = if false {
        \\        makeUnitStruct(3)
        \\    } else {
        \\        makeUnitStruct(4)
        \\    };
        \\};
    ;

    var result = try e2e.runSource("unit_structure_if_expression.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n4\n");
}

test "match expressions can return structures without runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item makeUnitStruct(message: i64): UnitStruct = .{
        \\    field = printInt(message),
        \\};
        \\item main(): unit = {
        \\    val true_result: UnitStruct = match true {
        \\        true => makeUnitStruct(1),
        \\        false => makeUnitStruct(2),
        \\    };
        \\    val false_result: UnitStruct = match false {
        \\        true => makeUnitStruct(3),
        \\        false => makeUnitStruct(4),
        \\    };
        \\};
    ;

    var result = try e2e.runSource("unit_structure_match_expression.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n4\n");
}

test "functions can have only erased parameters" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item getValue(first: unit, second: UnitStruct): i64 = {
        \\    return 42;
        \\};
        \\item main(): unit = {
        \\    printInt(getValue(
        \\        printInt(1),
        \\        UnitStruct { field = printInt(2) }
        \\    ));
        \\};
    ;

    var result = try e2e.runSource("only_erased_function_parameters.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n2\n42\n");
}

test "structures can contain nested structures without runtime representation" {
    const source =
        \\item { printInt } = import "builtin";
        \\item UnitStruct = structure {
        \\    field: unit;
        \\};
        \\item Outer = structure {
        \\    nested: UnitStruct;
        \\    value: i64;
        \\};
        \\item main(): unit = {
        \\    val outer: Outer = .{
        \\        nested = UnitStruct { field = printInt(1) },
        \\        value = 42,
        \\    };
        \\    val nested: UnitStruct = outer.nested;
        \\    printInt(outer.value);
        \\};
    ;

    var result = try e2e.runSource("nested_unit_structure_field.mt", source);
    defer result.deinit();

    try e2e.expectSuccessOutput(&result, "1\n42\n");
}
