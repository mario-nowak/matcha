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

    pub const parts = struct {
        test "splits a text into words" {
            const source =
                \\item { printInt, printString } = import "builtin";
                \\item findSpace(text: []u8, start: i64): i64 = {
                \\    var position = start;
                \\    while position < text.length and text[position] != ' ' {
                \\        position += 1;
                \\    }
                \\    position
                \\};
                \\item main(): unit = {
                \\    val text = "GET /grüße HTTP";
                \\    var start = 0;
                \\    while start < text.length {
                \\        val end = findSpace(text, start);
                \\        printString(text[start..end]);
                \\        start = end + 1;
                \\    }
                \\    if text[..3] == "GET" { printInt(1); }
                \\    printString(text[text.length - 4..]);
                \\    printString(text[4..][..2]);
                \\    printInt(text[3..3].length);
                \\    printInt(text[text.length..].length);
                \\    if text[..] == text { printInt(2); }
                \\};
            ;

            var result = try e2e.runSource("split_words.mt", source);
            defer result.deinit();

            try e2e.expectSuccessOutput(&result, "GET\n/grüße\nHTTP\n1\nHTTP\n/g\n0\n0\n2\n");
        }

        test "reports a range that does not fit" {
            inline for (.{
                .{ "1", "4", "range 1..4 is out of bounds for length 3" },
                .{ "4", "4", "range 4..4 is out of bounds for length 3" },
                .{ "-1", "2", "range -1..2 is out of bounds for length 3" },
                .{ "0", "-1", "range 0..-1 is out of bounds for length 3" },
                .{ "3", "1", "the start of range 3..1 is after its end" },
            }) |case| {
                const source = "item cut(text: []u8, start: i64, end: i64): []u8 = text[start..end];\n" ++
                    "item main(): unit = { val part = cut(\"abc\", " ++ case[0] ++ ", " ++ case[1] ++ "); };\n";

                var result = try e2e.runSource("range_out_of_bounds.mt", source);
                defer result.deinit();

                try e2e.expectRuntimeError(&result, "runtime error: range out of bounds\n  --> ");
                try e2e.expectContains(result.stderr, "/range_out_of_bounds.mt:1:56\n  " ++ case[2]);
            }
        }

        test "reports a range outside of brackets" {
            inline for (.{ "2..5", "..5", "\"abc\"[(0..1)]", "\"abc\"[0..1..2]" }) |expression| {
                const source = "item main(): unit = { val range = " ++ expression ++ "; };\n";

                var result = try e2e.runSource("range_outside_of_brackets.mt", source);
                defer result.deinit();

                try e2e.expectCompileDiagnostic(&result, "a range is only allowed in brackets, such as 'text[2..5]'");
            }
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
