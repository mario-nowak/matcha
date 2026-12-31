const e2e = @import("helpers.zig");

pub const references = struct {
    test "changes variables, fields and elements of the caller" {
        const source =
            \\item { printInt } = import "builtin";
            \\item Point = structure { x: i64; y: i64; };
            \\item Line = structure { from: Point; to: Point; };
            \\item increase(value: &i64): unit = { value.* += 10; };
            \\item swap(first: &i64, second: &i64): unit = {
            \\    val old = first.*;
            \\    first.* = second.*;
            \\    second.* = old;
            \\};
            \\item main(): unit = {
            \\    var line = Line { from = Point { x = 1, y = 2 }, to = Point { x = 3, y = 4 } };
            \\    increase(&line.to.y);
            \\    printInt(line.to.y);
            \\    val from = &line.from;
            \\    increase(&from.*.x);
            \\    printInt(line.from.x);
            \\    var numbers = [1, 2, 3];
            \\    val last = 2;
            \\    increase(&numbers[last]);
            \\    printInt(numbers[last]);
            \\    swap(&line.from.y, &line.to.x);
            \\    printInt(line.from.y);
            \\    printInt(line.to.x);
            \\};
        ;

        var result = try e2e.runSource("references_to_parts.mt", source);
        defer result.deinit();

        try e2e.expectSuccessOutput(&result, "14\n11\n13\n3\n2\n");
    }

    test "lets the methods of a parser move its position" {
        const source =
            \\item { printInt, printString } = import "builtin";
            \\item Parser = structure {
            \\    input: []u8;
            \\    position: i64;
            \\    item isAtEnd(self: *Parser): boolean = self.*.position == self.*.input.length;
            \\    item peek(self: *Parser): u8 = self.*.input[self.*.position];
            \\    item skipSpaces(self: &Parser): unit = {
            \\        while not self.*.isAtEnd() and self.*.peek() == ' ' { self.*.position += 1; }
            \\    };
            \\    item nextWord(self: &Parser): []u8 = {
            \\        self.*.skipSpaces();
            \\        val start = self.*.position;
            \\        while not self.*.isAtEnd() and self.*.peek() != ' ' { self.*.position += 1; }
            \\        self.*.input[start..self.*.position]
            \\    };
            \\};
            \\item main(): unit = {
            \\    var parser = Parser { input = "  one two", position = 0 };
            \\    printString(parser.nextWord());
            \\    printString(parser.nextWord());
            \\    printInt(parser.position);
            \\};
        ;

        var result = try e2e.runSource("reference_receivers.mt", source);
        defer result.deinit();

        try e2e.expectSuccessOutput(&result, "one\ntwo\n9\n");
    }

    test "keeps a copied argument apart from a reference to the same variable" {
        const source =
            \\item { printInt } = import "builtin";
            \\item Point = structure { x: i64; y: i64; };
            \\item readAfterWrite(copied: Point, original: &Point): i64 = {
            \\    original.*.x = 100;
            \\    copied.x
            \\};
            \\item main(): unit = {
            \\    var point = Point { x = 1, y = 2 };
            \\    printInt(readAfterWrite(point, &point));
            \\    printInt(point.x);
            \\};
        ;

        var result = try e2e.runSource("copied_argument_and_reference.mt", source);
        defer result.deinit();

        try e2e.expectSuccessOutput(&result, "1\n100\n");
    }

    test "points a reader at another variable" {
        const source =
            \\item { printInt } = import "builtin";
            \\item main(): unit = {
            \\    val small = 1;
            \\    val large = 9;
            \\    var reader = *small;
            \\    printInt(reader.* * 2);
            \\    reader = if small < large { *large } else { *small };
            \\    printInt(reader.*);
            \\    val nothing = unit;
            \\    val empty = *nothing;
            \\    if empty.* == unit { printInt(3); }
            \\};
        ;

        var result = try e2e.runSource("changing_reader.mt", source);
        defer result.deinit();

        try e2e.expectSuccessOutput(&result, "2\n9\n3\n");
    }

    test "moves a slice forward through a reference" {
        const source =
            \\item { printString } = import "builtin";
            \\item skipSpaces(text: &[]u8): unit = {
            \\    while text.*.length > 0 and text.*[0] == ' ' { text.* = text.*[1..]; }
            \\};
            \\item main(): unit = {
            \\    var text = "   abc";
            \\    skipSpaces(&text);
            \\    printString(text);
            \\};
        ;

        var result = try e2e.runSource("reference_to_slice.mt", source);
        defer result.deinit();

        try e2e.expectSuccessOutput(&result, "abc\n");
    }

    test "shows where a reference is created and where it is still used" {
        const source =
            \\item { printInt } = import "builtin";
            \\item main(): unit = {
            \\    var count = 1;
            \\    val reader = *count;
            \\    count = 2;
            \\    printInt(reader.*);
            \\};
        ;

        var result = try e2e.runSource("write_while_reader_in_use.mt", source);
        defer result.deinit();

        try e2e.expectCompileDiagnostic(&result, "error: cannot write to 'count' while a read reference to it is still in use\n");
        try e2e.expectContains(result.stderr, "note: the reference is created here\n");
        try e2e.expectContains(result.stderr, "/write_while_reader_in_use.mt:4:18\n");
        try e2e.expectContains(result.stderr, "note: the reference is still used here\n");
        try e2e.expectContains(result.stderr, "/write_while_reader_in_use.mt:6:20\n");
    }
};
