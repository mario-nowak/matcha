item Json[source] = moving union {
    Null,
    Boolean: boolean,
    Number: int,
    Text: text -> source,
    List: List<Json[source]>,
    Object: List<Member[source]>,
};
item Member[source] = moving structure { key: text -> source; value: Json[source]; };
item JsonError = error { Unexpected: int, OutOfMemory };

item Parser[source] = structure { input: text -> source; position: int; allocator: Allocator; };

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

item parseText[source](self: &Parser[source]): text -> source ! JsonError = {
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

item parseNumber[source](self: &Parser[source]): Json[source] ! JsonError = {
    val start = self.*.position;
    var number = 0;
    while self.*.peek() >= '0' and self.*.peek() <= '9' {
        number = number * 10 + (self.*.peek() - '0');
        self.*.skip();
    }
    if self.*.position == start { return .Unexpected(start); }
    return Json.Number(number);
};

item parseList[source](self: &Parser[source]): Json[source] ! JsonError = {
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

item parseObject[source](self: &Parser[source]): Json[source] ! JsonError = {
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

item parseValue[source](self: &Parser[source]): Json[source] ! JsonError = {
    self.*.skipWhitespace();
    return match self.*.peek() {
        '{' => try self.*.parseObject(),
        '[' => try self.*.parseList(),
        '"' => Json.Text(try self.*.parseText()),
        else => try self.*.parseNumber(),
    };
};

item find[source](json: *Json[source], name: text): ?*Json[source] -> json.* = {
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

item getText[source](json: *Json[source]): ?text -> source = match json.* {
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
