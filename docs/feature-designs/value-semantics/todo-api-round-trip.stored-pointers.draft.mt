// DRAFT from 2026-12-17. This file does not compile. It is `todo-api-round-trip.automatic-frees.draft.mt`, ported to the model
// with stored pointers. `stored-pointers-findings.md` has the reasoning and the findings of all four ports.
// Put the two files side by side to compare them.
//
// The rules that this port uses:
// 1. There is no `alias` keyword. A pointer is a value with a type: `*T` reads one value, `&T` writes one value,
//    `[]T` is a slice, `&[]T` is a slice that can write, and `text` is a slice of valid UTF-8 bytes.
//    All type signs are on the left: `?Request`, `[]StationStatistics`.
// 2. A structure can hold a pointer in a field. It needs no special kind, so `alias structure` is gone.
// 3. Parameters: `x: T` reads, `x: &T` writes and is called with `f(&x)`, `^x: T` owns and is called with `f(^x)`.
//    A method call takes the pointer that `self` asks for.
// 4. The compiler tracks for each place what it points into. While a pointer is used, nothing may free or move
//    the memory that it points into.
// 5. A function that keeps a pointer says what the pointer points into, with an arrow from the pointer to that
//    memory. After a type, the whole value points there: `): text -> content`. In braces after a type, one field
//    points there: `): Test { firstName -> row }`. The arrow can point at a path, such as `self.content`.
//    The same two forms stand on a `&` parameter that keeps a pointer: `words: &List<text> -> word`.
//    A signature without an arrow keeps nothing. This port writes each arrow, to count them.
//    The compiler could infer the arrows of functions that are not exported.
// 6. `val x = list[0]` is a copy for a plain type and an error for an owning type. `*list[0]` and `&list[0]` point at it.
// 7. Everything else is as in `learning-matcha-systems.draft.mt`: allocators, automatic frees, resources, errors, and `Io`.
//
// Two assumptions that were not discussed:
// a. A `for` or `match` binding reads the element or the payload without a copy.
// b. A function that has a write pointer `out: &String` passes it on as `&out`, so each call that writes shows the `&`.
//
// What the port shows:
// 1. No arrow in the whole program. The parser holds a slice of its input, but no function keeps a pointer:
//    `JsonParser.parse` returns a tree that owns all its data.
// 2. All changes are spelling: `self: &JsonParser`, `out: &String`, `var parser`.
// 3. Friction 3 of `todo-api-round-trip.draft.mt` can go away. An error could not carry a `text`, because `text`
//    was an alias type and could not be a field. Now a field can hold a `text`, and a literal blocks nothing.
//    So `Expected` could carry the expected keyword. The code below still carries one byte, to stay comparable.
// 4. The curl arguments are a fixed array of `text`, which is a normal value. It points into `payload` during the call.


// # json.mt

item { Allocator, OutOfMemory } = import "standard/memory";
item { Output } = import "standard/io";

// A JSON value. Numbers are ints only, because Matcha has no floating-point type yet.
export item Json = owning union {
    Null,
    Boolean: boolean,
    Number: int,
    Text: String,
    List: List<Json>,
    Object: List<Member>,

    // Writes compact JSON. It allocates nothing beyond the growth of `out`.
    item writeTo(self: Json, out: &String, allocator: Allocator): unit ! OutOfMemory = match self {
        .Null => try out.append("null", allocator),
        .Boolean(value) => try out.append(if value { "true" } else { "false" }, allocator),
        .Number(value) => try out.appendInt(value, allocator),
        .Text(content) => try writeQuoted(&out, content, allocator),
        .List(values) => {
            try out.append("[", allocator);
            var index = 0;
            while index < values.length : index += 1 {
                if index > 0 {
                    try out.append(",", allocator);
                }
                try values[index].writeTo(&out, allocator);
            }
            try out.append("]", allocator);
        },
        .Object(members) => {
            try out.append("{", allocator);
            var index = 0;
            while index < members.length : index += 1 {
                if index > 0 {
                    try out.append(",", allocator);
                }
                try writeQuoted(&out, members[index].key, allocator);
                try out.append(":", allocator);
                try members[index].value.writeTo(&out, allocator);
            }
            try out.append("}", allocator);
        },
    };
};

export item Member = owning structure {
    key: String;
    value: Json;
};

// Writes `content` as a JSON string literal.
export item writeQuoted(out: &String, content: text, allocator: Allocator): unit ! OutOfMemory = {
    try out.append("\"", allocator);
    for byte in content.bytes() {
        match byte {
            '"' => try out.append("\\\"", allocator),
            '\\' => try out.append("\\\\", allocator),
            '\n' => try out.append("\\n", allocator),
            '\r' => try out.append("\\r", allocator),
            '\t' => try out.append("\\t", allocator),
            else => try out.appendByte(byte, allocator),
        };
    }
    try out.append("\"", allocator);
};

// Plain data: a case and a position. The message is made in `writeTo`, when it is reported.
export item JsonError = error {
    UnexpectedEnd: structure { position: int; },
    UnexpectedCharacter: structure { position: int; },
    Expected: structure { position: int; character: byte; }, // See friction 3 in `todo-api-round-trip.draft.mt`.
    UnterminatedString: structure { position: int; },
    UnsupportedEscape: structure { position: int; },
    OnlyIntegers: structure { position: int; },
    TrailingContent: structure { position: int; },
    OutOfMemory,

    item writeTo(self: JsonError, out: Output): unit = {
        match self {
            .UnexpectedEnd(error) => { out.write("unexpected end of input at position "); out.writeInt(error.position); },
            .UnexpectedCharacter(error) => { out.write("unexpected character at position "); out.writeInt(error.position); },
            .Expected(error) => {
                out.write("expected '");
                out.writeByte(error.character);
                out.write("' at position ");
                out.writeInt(error.position);
            },
            .UnterminatedString(error) => { out.write("unterminated string at position "); out.writeInt(error.position); },
            .UnsupportedEscape(error) => { out.write("unsupported string escape at position "); out.writeInt(error.position); },
            .OnlyIntegers(error) => { out.write("only integer numbers are supported, at position "); out.writeInt(error.position); },
            .TrailingContent(error) => { out.write("unexpected trailing content at position "); out.writeInt(error.position); },
            .OutOfMemory => out.write("out of memory"),
        };
    };
};

// A normal structure that holds a slice of the input. It allocates only the values that the tree keeps.
export item JsonParser = structure {
    input: text;
    position: int;

    item parse(input: text, allocator: Allocator): Json ! JsonError = {
        var parser = JsonParser { input = input, position = 0 };
        val json = try parser.parseValue(allocator);

        parser.skipWhitespace();
        if parser.position < input.length {
            return .TrailingContent(.{ position = parser.position });
        }

        return json;
    };

    item parseValue(self: &JsonParser, allocator: Allocator): Json ! JsonError = {
        self.skipWhitespace();

        return match self.peek() {
            '{' => self.parseObject(allocator),
            '[' => self.parseList(allocator),
            '"' => .Text(try self.parseText(allocator)),
            't' => {
                try self.expectKeyword("true");
                .Boolean(true)
            },
            'f' => {
                try self.expectKeyword("false");
                .Boolean(false)
            },
            'n' => {
                try self.expectKeyword("null");
                .Null
            },
            0 => .UnexpectedEnd(.{ position = self.position }),
            else => self.parseNumber(),
        };
    };

    // Checks the keyword and moves behind it. The caller builds the value, so nothing owned moves in here.
    item expectKeyword(self: &JsonParser, keyword: text): unit ! JsonError = {
        val end = self.position + keyword.length;
        if end > self.input.length or self.input[self.position..end] != keyword { // A slice: no copy.
            return .Expected(.{ position = self.position, character = keyword.getByteAt(0) });
        }
        self.position = end;
    };

    item parseNumber(self: &JsonParser): Json ! JsonError = {
        val start = self.position;
        if self.peek() == '-' {
            self.skip();
        }
        while JsonParser.isDigit(self.peek()) {
            self.skip();
        }

        val digits = self.input[start..self.position];
        return match {
            digits == "" or digits == "-" => .UnexpectedCharacter(.{ position = self.position }),
            self.peek() == '.' or self.peek() == 'e' or self.peek() == 'E' => .OnlyIntegers(.{ position = self.position }),
            else => .Number(digits.toInt() catch { else => return .UnexpectedCharacter(.{ position = start }) }),
        };
    };

    item parseText(self: &JsonParser, allocator: Allocator): String ! JsonError = {
        self.skip(); // The opening quote.
        var content = String.empty();

        loop {
            val position = self.position;
            val character = self.next();
            match character {
                '"' => {
                    return content;
                },
                0 => {
                    return .UnterminatedString(.{ position = position });
                },
                '\\' => {
                    val escaped: byte = match self.next() {
                        '"' => '"',
                        '\\' => '\\',
                        '/' => '/',
                        'n' => '\n',
                        'r' => '\r',
                        't' => '\t',
                        // `\uXXXX`, `\b` and `\f` are still rejected, as in the original.
                        else => {
                            return .UnsupportedEscape(.{ position = position });
                        },
                    };
                    try content.appendByte(escaped, allocator);
                },
                else => try content.appendByte(character, allocator),
            };
        }
    };

    item parseList(self: &JsonParser, allocator: Allocator): Json ! JsonError = {
        self.skip(); // The opening bracket.
        var values: List<Json> = [];
        self.skipWhitespace();
        if self.peek() == ']' {
            self.skip();
            return .List(values);
        }

        loop {
            val value = try self.parseValue(allocator);
            try values.append(^value, allocator); // If `append` fails, it frees `value` itself.

            self.skipWhitespace();
            match self.next() {
                ',' => unit,
                ']' => {
                    return .List(values);
                },
                else => {
                    return .Expected(.{ position = self.position - 1, character = ']' });
                },
            };
        }
    };

    item parseObject(self: &JsonParser, allocator: Allocator): Json ! JsonError = {
        self.skip(); // The opening brace.
        var members: List<Member> = [];
        self.skipWhitespace();
        if self.peek() == '}' {
            self.skip();
            return .Object(members);
        }

        loop {
            self.skipWhitespace();
            if self.peek() != '"' {
                return .Expected(.{ position = self.position, character = '"' });
            }
            val key = try self.parseText(allocator);

            self.skipWhitespace();
            if self.next() != ':' {
                return .Expected(.{ position = self.position - 1, character = ':' });
            }

            val value = try self.parseValue(allocator);
            try members.append(.{ key = key, value = value }, allocator);

            self.skipWhitespace();
            match self.next() {
                ',' => unit,
                '}' => {
                    return .Object(members);
                },
                else => {
                    return .Expected(.{ position = self.position - 1, character = '}' });
                },
            };
        }
    };

    // Returns the next byte, or 0 at the end of the input.
    item peek(self: JsonParser): byte = if self.position < self.input.length { self.input.getByteAt(self.position) } else { 0 };

    item next(self: &JsonParser): byte = {
        val character = self.peek();
        self.skip();
        return character;
    };

    item skip(self: &JsonParser): unit = {
        self.position += 1;
    };

    item skipWhitespace(self: &JsonParser): unit = {
        while JsonParser.isWhitespace(self.peek()) {
            self.skip();
        }
    };

    item isDigit(character: byte): boolean = character >= '0' and character <= '9';

    item isWhitespace(character: byte): boolean = match character {
        ' ' => true,
        '\n' => true,
        '\r' => true,
        '\t' => true,
        else => false,
    };
};


// # todo.mt

// A todo of the JSONPlaceholder API.
export item Todo = owning structure {
    id: int;
    userId: int;
    title: String;
    completed: boolean;

    item fromJson(json: Json, allocator: Allocator): Todo ! TodoError = {
        val members = match json { // A read pointer to the payload: nothing is copied.
            .Object(members) => members,
            else => {
                return .NotAnObject;
            },
        };
        var id = 0;
        var user_id = 0;
        var title = String.empty();
        var completed = false;
        var found_fields = 0;

        for member in members {
            match member.key {
                "id" => {
                    id = match member.value {
                        .Number(value) => value,
                        else => {
                            return .WrongType(.{ field = .Id });
                        },
                    };
                    found_fields += 1;
                },
                "userId" => {
                    user_id = match member.value {
                        .Number(value) => value,
                        else => {
                            return .WrongType(.{ field = .UserId });
                        },
                    };
                    found_fields += 1;
                },
                "title" => {
                    match member.value {
                        .Text(value) => try title.set(value, allocator), // A copy. See friction 4 in `todo-api-round-trip.draft.mt`.
                        else => {
                            return .WrongType(.{ field = .Title });
                        },
                    };
                    found_fields += 1;
                },
                "completed" => {
                    completed = match member.value {
                        .Boolean(value) => value,
                        else => {
                            return .WrongType(.{ field = .Completed });
                        },
                    };
                    found_fields += 1;
                },
                else => unit,
            };
        }

        if found_fields != 4 {
            return .MissingFields;
        }

        return .{ id = id, userId = user_id, title = title, completed = completed };
    };

    // Writes the JSON directly, without a `Json` tree in between. See friction 5 in `todo-api-round-trip.draft.mt`.
    item writeJson(self: Todo, out: &String, allocator: Allocator): unit ! OutOfMemory = {
        try out.append("{\"id\":", allocator);
        try out.appendInt(self.id, allocator);
        try out.append(",\"userId\":", allocator);
        try out.appendInt(self.userId, allocator);
        try out.append(",\"title\":", allocator);
        try writeQuoted(&out, self.title, allocator);
        try out.append(",\"completed\":", allocator);
        try out.append(if self.completed { "true" } else { "false" }, allocator);
        try out.append("}", allocator);
    };

    // Writes: Todo #1 (user 1): "delectus aut autem" [open]
    item describe(self: Todo, out: Output): unit = {
        out.write("Todo #");
        out.writeInt(self.id);
        out.write(" (user ");
        out.writeInt(self.userId);
        out.write("): \"");
        out.write(self.title);
        out.write(if self.completed { "\" [done]\n" } else { "\" [open]\n" });
    };
};

item TodoField = union { Id, UserId, Title, Completed };

export item TodoError = error {
    NotAnObject,
    WrongType: structure { field: TodoField; },
    MissingFields,
    OutOfMemory,
};


// # main.mt

item { System, ProcessError } = import "standard/io";

item MainError = error {
    Process: ProcessError,
    Json: JsonError,
    Todo: TodoError,
    OutOfMemory,
};

// Fetches the todo, changes it, sends it, and prints each step.
item main(system: System): unit ! MainError = {
    val TODO_API_URL = "https://jsonplaceholder.typicode.com/todos/1";
    val out = system.io.output();

    // `run` fails when curl exits with a non-zero status. `--fail-with-body` makes HTTP errors do that.
    // The arguments are a fixed array of `text`: nothing is allocated for them.
    val response = try system.io.run("curl", ["--silent", "--show-error", "--fail-with-body", TODO_API_URL], system.allocator) as .Process;
    var todo = try readTodo(response, system.allocator, out);
    out.write("Fetched: ");
    todo.describe(out);

    try todo.title.append(" (reviewed)", system.allocator);
    todo.completed = true;

    var payload = String.empty();
    try todo.writeJson(&payload, system.allocator);
    out.write("Sending: ");
    out.write(payload);
    out.write("\n");

    val update_response = try system.io.run("curl", [
        "--silent",
        "--show-error",
        "--fail-with-body",
        "--request",
        "PUT",
        "--header",
        "Content-Type: application/json; charset=UTF-8",
        "--data",
        payload, // A `String` as a `text` element: the array points into `payload` and blocks it during the call.
        TODO_API_URL,
    ], system.allocator) as .Process;
    val updated_todo = try readTodo(update_response, system.allocator, out);
    out.write("Updated: ");
    updated_todo.describe(out);
};

// Parses a response into a `Todo`, and reports what went wrong before it returns the error.
item readTodo(response: text, allocator: Allocator, out: Output): Todo ! MainError = {
    val json = JsonParser.parse(response, allocator) catch (error) {
        out.write("Invalid JSON: ");
        error.writeTo(out);
        out.write("\n");
        return .Json(error);
    };

    return Todo.fromJson(json, allocator) catch (error) {
        out.write("Invalid todo\n");
        return .Todo(error);
    };
};
