const e2e = @import("helpers.zig");

pub const strings = struct {
    pub const printing = struct {
        test "prints literals with escapes and bytes outside of ASCII" {
            const source =
                \\item { printString } = import "builtin";
                \\item main(): unit = {
                \\    printString("Hello, Matcha!");
                \\    printString("tab\there, \"quoted\", back\\slash");
                \\    printString("");
                \\    printString("Grüße");
                \\};
            ;

            var result = try e2e.runSource("print_strings.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "Hello, Matcha!\ntab\there, \"quoted\", back\\slash\n\nGrüße\n");
        }
    };

    pub const bytes = struct {
        test "counts, reads and loops over the bytes of a string" {
            const source =
                \\item { printInt } = import "builtin";
                \\item count(text: []u8, wanted: u8): i64 = {
                \\    var count = 0;
                \\    for byte in text {
                \\        if byte == wanted { count += 1; }
                \\    }
                \\    count
                \\};
                \\item main(): unit = {
                \\    printInt(count("banana", 97));
                \\    printInt("ü".length);
                \\    if "abc"[1] == 98 { printInt(1); }
                \\};
            ;

            var result = try e2e.runSource("string_bytes.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "3\n2\n1\n");
        }

        test "reports an index after the last byte" {
            const source =
                \\item read(text: []u8, index: i64): u8 = text[index];
                \\item main(): unit = { val byte = read("abc", 3); };
            ;

            var result = try e2e.runSource("string_index.mt", source);
            defer result.deinit();

            try e2e.expectRuntimeError(&result, "runtime error: index out of bounds\n  --> ");
            try e2e.expectContains(result.stderr, "index 3 is out of bounds for length 3");
        }

        test "reads the string from before the index replaced it" {
            const source =
                \\item { printInt } = import "builtin";
                \\item main(): unit = {
                \\    var text = "abcdef";
                \\    val byte = text[{ text = "x"; 4 }];
                \\    if byte == 101 { printInt(text.length); }
                \\};
            ;

            var result = try e2e.runSource("string_replaced_by_index.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "1\n");
        }
    };

    pub const byte_literals = struct {
        test "compares, calculates with and matches single bytes" {
            const source =
                \\item { printInt, printString } = import "builtin";
                \\item describe(byte: u8): []u8 = match byte {
                \\    '{' => "brace",
                \\    '"' => "quote",
                \\    '\n' => "line break",
                \\    else => "other",
                \\};
                \\item main(): unit = {
                \\    for byte in "{\"\nü" { printString(describe(byte)); }
                \\    if "7"[0] - '0' == 7 { printInt(1); }
                \\    if "abc"[1] == 'b' { printInt(2); }
                \\};
            ;

            var result = try e2e.runSource("byte_literals.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "brace\nquote\nline break\nother\nother\n1\n2\n");
        }

        test "reports a character that needs more than one byte" {
            const source =
                \\item main(): unit = { val byte = 'ü'; };
            ;

            var result = try e2e.runSource("byte_literal_outside_ascii.mt", source);
            defer result.deinit();

            try e2e.expectCompileDiagnostic(&result, "a byte literal can only hold an ASCII character, use a string for \"ü\"");
        }
    };

    pub const equality = struct {
        test "compares the contents, also inside of a structure" {
            const source =
                \\item { printInt } = import "builtin";
                \\item Person = structure { name: []u8; age: u8; };
                \\item main(): unit = {
                \\    val name = "Ada";
                \\    if name == "Ada" { printInt(1); }
                \\    if name != "Eva" { printInt(2); }
                \\    if name != "Ada Lovelace" { printInt(3); }
                \\    val first = Person { name = name, age = 36 };
                \\    val second = Person { name = "Ada", age = 36 };
                \\    if first == second { printInt(4); }
                \\};
            ;

            var result = try e2e.runSource("string_equality.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "1\n2\n3\n4\n");
        }
    };
};
