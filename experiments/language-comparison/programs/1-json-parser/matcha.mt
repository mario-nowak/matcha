item Json = moving union {
    Null,
    Boolean: boolean,
    Number: int,
    Text: text,
    List: List<Json>,
    Object: List<Member>,
};
item Member = moving structure { key: text; value: Json; };
item JsonError = error { Unexpected: int, OutOfMemory };

item Parser = structure { input: text; position: int; allocator: Allocator; };

item peek(self: *Parser): byte = match {
    self.*.position < self.*.input.length => self.*.input.bytes()[self.*.position],
    else => 0,
};

item skip(self: &Parser): unit = { self.*.position += 1; };

item skipWhitespace(self: &Parser): unit = {
    while self.*.peek() == ' ' { self.*.skip(); }
};

item expect(self: &Parser, character: byte): unit ! JsonError = {
    if self.*.peek() != character { return .Unexpected(self.*.position); }
    self.*.skip();
};

item parseText(self: &Parser): text -> self.*.input[_] ! JsonError = {
    try self.*.expect('"');
    val start = self.*.position;
    while self.*.peek() != '"' {
        if self.*.peek() == 0 { return .Unexpected(start); }
        self.*.skip();
    }
    val end = self.*.position;
    self.*.skip();
    return self.*.input[start..end];
};

item parseNumber(self: &Parser): Json ! JsonError = {
    val start = self.*.position;
    var number = 0;
    while self.*.peek() >= '0' and self.*.peek() <= '9' {
        number = number * 10 + (self.*.peek() - '0');
        self.*.skip();
    }
    if self.*.position == start { return .Unexpected(start); }
    return Json.Number(number);
};

item parseList(self: &Parser): Json -> self.*.input[_] ! JsonError = {
    try self.*.expect('[');
    var values = List<Json>.empty(self.*.allocator);
    errdefer free(^values);
    while self.*.peek() != ']' {
        val value = try self.*.parseValue();
        try values.append(^value);
        self.*.skipWhitespace();
        if self.*.peek() == ',' { self.*.skip(); }
    }
    self.*.skip();
    return Json.List(values);
};

item parseObject(self: &Parser): Json -> self.*.input[_] ! JsonError = {
    try self.*.expect('{');
    var members = List<Member>.empty(self.*.allocator);
    errdefer free(^members);
    self.*.skipWhitespace();
    while self.*.peek() != '}' {
        val key = try self.*.parseText();
        self.*.skipWhitespace();
        try self.*.expect(':');
        val value = try self.*.parseValue();
        try members.append(^Member { key = key, value = value });
        self.*.skipWhitespace();
        if self.*.peek() == ',' { self.*.skip(); self.*.skipWhitespace(); }
    }
    self.*.skip();
    return Json.Object(members);
};

item parseValue(self: &Parser): Json -> self.*.input[_] ! JsonError = {
    self.*.skipWhitespace();
    return match self.*.peek() {
        '{' => try self.*.parseObject(),
        '[' => try self.*.parseList(),
        '"' => Json.Text(try self.*.parseText()),
        else => try self.*.parseNumber(),
    };
};

item find(json: *Json, name: text): ?*Json -> json.* = {
    match json.* {
        Object(members) => {
            for member in members.*.items() {
                if member.*.key == name { return *member.*.value; }
            }
        }
        else => {}
    }
    return null;
};

// The text points into the input, not into the tree. So it can stay after the tree is freed.
item getText(json: *Json): ?text -> json.*.Text[_] = match json.* {
    Text(content) => content.*,
    else => null,
};

item readTitle(input: text, allocator: Allocator): ?text -> input[_] ! JsonError = {
    var parser = Parser { input = input, position = 0, allocator = allocator };
    val json = try parser.parseValue();
    defer free(^json);
    val title = find(*json, "title") orelse return null;
    return getText(title);
};
