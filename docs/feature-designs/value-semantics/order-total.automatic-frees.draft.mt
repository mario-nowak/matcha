// DRAFT from 2026-12-20. This file does not compile. It is the automatic-frees version of
// `order-total.explicit-frees.draft.mt`. It uses option B of open point 20.1,
// like `todo-server.automatic-frees.draft.mt`.
// Put the two files side by side to compare them. Only the frees differ.
// This one makes many small values that all die at the end of the request, which is where an arena should pay off.
//
// A request handler that adds up an order:
//     POST /orders/total   with a body like {"items":[{"price":250,"quantity":2},{"price":100,"quantity":1}]}
//     answers              600
// It parses the body into a tree of nodes in the arena, reads the tree, and sends the total.
//
// The rules are the six rules in `log-export.explicit-frees.draft.mt`, with automatic frees for memory:
// - The compiler frees an owner that only owns memory at the end of its scope, unless it was moved.
//   That covers `String`, `List`, and `Arena`. `free(^x)` still exists, to free something early.
// - A resource, such as a `Connection`, must still be consumed explicitly on each path.
// - An arena is memory, so the compiler frees it too.
//   A value from an arena stays a reference, written `-> new scratch.*`.
// - Allocation stays explicit. Each allocation names its allocator, and each `try` stays.
// Rules 7 and 8 stay as in the explicit-frees version:
// 7. `create(self: *Arena, ^value: T): *T -> new self.*, value.*` moves a value into a new place in the arena
//    and returns a read reference to it. The result also points wherever the value's references point.
//    The tree is built from the leaves up and never changes, so read references are enough.
// 8. `copy(self: *Arena, items: []T): []T -> new self.*, items[_].*` copies a run of values into the arena.
//
// What changes in this program:
// - 5 lines go away. They are the `defer free` lines for `children`, `members`, `body`, `scratch`, and `response`.
// - The compiler frees `body`, `scratch`, and `response` at the end of `handle`.
//   `scratch` still frees all nodes at once.
// - The tree points into `body` and `scratch`. Both live until the end of `handle`, so neither free comes too early.
// - Each `try` and each allocator stay. `handle` only borrows `connection`, so it consumes no resource.
//
// The tree has no parent pointers. A parent points at its children, and children are built first.

item { Allocator, Arena, OutOfMemory } = import "standard/memory";
item { Io, Connection, IoError } = import "standard/io";

item JsonError = error {
    UnexpectedEnd,
    UnexpectedCharacter,
};

item OrderError = error {
    NotAnOrder,
};

// A plain union: each case holds a number or references, and owns nothing. So a node needs no free.
item Node = union {
    Number: int,
    Text: text,
    Array: []*Node,
    Object: []Member,
};

item Member = structure {
    key: text;
    value: *Node;
};

// The parser reads the body. `input` points into it, and `position` is the next byte to read.
item Parser = structure {
    input: text;
    position: int;
};

// # Parsing

item peek(parser: *Parser): byte ! JsonError = {
    if parser.*.position >= parser.*.input.length {
        return .UnexpectedEnd;
    }
    return parser.*.input[parser.*.position];
};

item skipSpace(parser: &Parser): unit = {
    while parser.*.position < parser.*.input.length and parser.*.input[parser.*.position] == ' ' {
        parser.*.position += 1;
    }
};

item expect(parser: &Parser, expected: byte): unit ! JsonError = {
    skipSpace(&parser.*);
    if try peek(*parser.*) != expected {
        return .UnexpectedCharacter;
    }
    parser.*.position += 1;
};

// Reads the end of an array or object, or the comma before the next element. The parser is lenient: it also
// accepts elements without a comma between them.
item isEnd(parser: &Parser, closing: byte): boolean ! JsonError = {
    skipSpace(&parser.*);
    val next = try peek(*parser.*);
    if next == closing or next == ',' {
        parser.*.position += 1;
    }
    return next == closing;
};

// The text points into the body. Escapes are not supported.
item parseText(parser: &Parser): text -> parser.*.input[_] ! JsonError = {
    try expect(&parser.*, '"');
    val start = parser.*.position;
    while try peek(*parser.*) != '"' {
        parser.*.position += 1;
    }
    parser.*.position += 1;
    return parser.*.input[start..parser.*.position - 1];
};

item parseNumber(parser: &Parser): int ! JsonError = {
    skipSpace(&parser.*);
    var value = 0;
    while parser.*.position < parser.*.input.length and isDigit(parser.*.input[parser.*.position]) {
        value = value * 10 + (parser.*.input[parser.*.position] - '0');
        parser.*.position += 1;
    }
    return value;
};

// The result is a node in the arena. Its texts point into the body.
item parseValue(parser: &Parser, scratch: *Arena, allocator: Allocator): *Node -> new scratch.*, parser.*.input[_] ! JsonError || OutOfMemory = {
    skipSpace(&parser.*);
    return match try peek(*parser.*) {
        '{' => try parseObject(&parser.*, scratch, allocator),
        '[' => try parseArray(&parser.*, scratch, allocator),
        '"' => try scratch.*.create(Node.Text(try parseText(&parser.*))),
        else => try scratch.*.create(Node.Number(try parseNumber(&parser.*))),
    };
};

// The children are collected in a heap list first, because the arena cannot grow a run in place.
// Then they are copied into the arena. The compiler frees the heap list at the end of the function.
item parseArray(parser: &Parser, scratch: *Arena, allocator: Allocator): *Node -> new scratch.*, parser.*.input[_] ! JsonError || OutOfMemory = {
    try expect(&parser.*, '[');
    var children = List<*Node>.empty(allocator);
    while not try isEnd(&parser.*, ']') {
        try children.append(try parseValue(&parser.*, scratch, allocator));
    }
    return try scratch.*.create(Node.Array(try scratch.*.copy(children.items())));
};

item parseObject(parser: &Parser, scratch: *Arena, allocator: Allocator): *Node -> new scratch.*, parser.*.input[_] ! JsonError || OutOfMemory = {
    try expect(&parser.*, '{');
    var members = List<Member>.empty(allocator);
    while not try isEnd(&parser.*, '}') {
        val key = try parseText(&parser.*);
        try expect(&parser.*, ':');
        val value = try parseValue(&parser.*, scratch, allocator);
        try members.append(^Member { key = key, value = value });
    }
    return try scratch.*.create(Node.Object(try scratch.*.copy(members.items())));
};

// # Reading the order

item findMember(node: *Node, key: text): *Node -> node.*.* ! OrderError = {
    val members = match node.* {
        .Object(members) => members,
        else => return .NotAnOrder,
    };
    for member in members {
        if member.*.key == key {
            return member.*.value;
        }
    }
    return .NotAnOrder;
};

item findNumber(node: *Node, key: text): int ! OrderError = {
    return match try findMember(node, key).* {
        .Number(value) => value,
        else => .NotAnOrder,
    };
};

item computeTotal(order: *Node): int ! OrderError = {
    val lines = match try findMember(order, "items").* {
        .Array(lines) => lines,
        else => return .NotAnOrder,
    };
    var total = 0;
    for line in lines {
        total += try findNumber(line.*, "price") * try findNumber(line.*, "quantity");
    }
    return total;
};

// # The handler

item handle(connection: &Connection, io: Io, allocator: Allocator): unit ! JsonError || OrderError || IoError || OutOfMemory = {
    var body = String.empty(allocator);
    try connection.*.readAllInto(&body);

    var scratch = try Arena(allocator);

    var parser = Parser { input = body.asText(), position = 0 };       // parser -> body
    val order = try parseValue(&parser, *scratch, allocator);          // order -> new scratch, body
    val total = try computeTotal(order);       // The last use of the tree.

    var response = String.empty(allocator);
    try response.appendInt(total);
    try connection.*.writeAll(response.asText());
};
