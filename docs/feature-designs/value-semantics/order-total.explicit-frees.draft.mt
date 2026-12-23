// DRAFT from 2026-12-20. This file does not compile. It is the second program for the experiment in
// `log-export.explicit-frees.draft.mt`: explicit frees for all memory, plus a request arena.
// This one makes many small values that all die at the end of the request, which is where an arena should pay off.
//
// A request handler that adds up an order:
//     POST /orders/total   with a body like {"items":[{"price":250,"quantity":2},{"price":100,"quantity":1}]}
//     answers              600
// It parses the body into a tree of nodes in the arena, reads the tree, and sends the total.
//
// The rules are the six rules in `log-export.explicit-frees.draft.mt`, plus:
// 7. `create(self: *Arena, ^value: T): *T -> new self.*` moves a value into a new place in the arena
//    and returns a read reference to it. The result also points wherever the value's references point.
//    The tree is built from the leaves up and never changes, so read references are enough.
// 8. `copy(self: *Arena, items: []T): []T -> new self.*` copies a run of values into the arena.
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
item Node[nodes, source] = union {
    Number: int,
    Text: text -> source,
    Array: [](*Node[nodes, source] -> nodes) -> nodes,
    Object: []Member[nodes, source] -> nodes,
};

item Member[nodes, source] = structure {
    key: text -> source;
    value: *Node[nodes, source] -> nodes;
};

// The parser reads the body. `input` points into it, and `position` is the next byte to read.
item Parser[source] = structure {
    input: text -> source;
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
item parseText[source](parser: &Parser[source]): text -> source ! JsonError = {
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
item parseValue[source](parser: &Parser[source], scratch: *Arena, allocator: Allocator): *Node[new scratch.*, source] -> new scratch.* ! JsonError || OutOfMemory = {
    skipSpace(&parser.*);
    return match try peek(*parser.*) {
        '{' => try parseObject(&parser.*, scratch, allocator),
        '[' => try parseArray(&parser.*, scratch, allocator),
        '"' => try scratch.*.create(Node.Text(try parseText(&parser.*))),
        else => try scratch.*.create(Node.Number(try parseNumber(&parser.*))),
    };
};

// The children are collected in a heap list first, because the arena cannot grow a run in place.
// Then they are copied into the arena, and the heap list is freed.
item parseArray[source](parser: &Parser[source], scratch: *Arena, allocator: Allocator): *Node[new scratch.*, source] -> new scratch.* ! JsonError || OutOfMemory = {
    try expect(&parser.*, '[');
    var children = List<*Node>.empty(allocator);
    defer free(^children);
    while not try isEnd(&parser.*, ']') {
        try children.append(try parseValue(&parser.*, scratch, allocator));
    }
    return try scratch.*.create(Node.Array(try scratch.*.copy(children.items())));
};

item parseObject[source](parser: &Parser[source], scratch: *Arena, allocator: Allocator): *Node[new scratch.*, source] -> new scratch.* ! JsonError || OutOfMemory = {
    try expect(&parser.*, '{');
    var members = List<Member>.empty(allocator);
    defer free(^members);
    while not try isEnd(&parser.*, '}') {
        val key = try parseText(&parser.*);
        try expect(&parser.*, ':');
        val value = try parseValue(&parser.*, scratch, allocator);
        try members.append(^Member { key = key, value = value });
    }
    return try scratch.*.create(Node.Object(try scratch.*.copy(members.items())));
};

// # Reading the order

item findMember[nodes, source](node: *Node[nodes, source], key: text): *Node[nodes, source] -> nodes ! OrderError = {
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
    defer free(^body);                         // Blocked while the parser or the tree points into `body`.
    try connection.*.readAllInto(&body);

    var scratch = try Arena(allocator);
    defer free(^scratch);                      // Blocked while a node is in use. Frees all nodes at once.

    var parser = Parser { input = body.asText(), position = 0 };       // parser -> body
    val order = try parseValue(&parser, *scratch, allocator);          // order -> new scratch, body
    val total = try computeTotal(order);       // The last use of the tree.

    var response = String.empty(allocator);
    defer free(^response);
    try response.appendInt(total);
    try connection.*.writeAll(response.asText());
};
