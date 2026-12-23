item Expression[nodes, source] = structure { form: Form[nodes, source]; line: int; };
item Form[nodes, source] = union {
    Number: int,
    Name: text -> source,
    Add: Pair[nodes, source],
    Call: Call[nodes, source],
};
item Pair[nodes, source] = structure {
    left: *Expression[nodes, source] -> nodes;
    right: *Expression[nodes, source] -> nodes;
};
item Call[nodes, source] = structure { callee: text -> source; argument: *Expression[nodes, source] -> nodes; };
item SyntaxError = error { Unexpected: int, OutOfMemory };

item Parser[source] = structure { input: text -> source; position: int; line: int; };

item peek(self: *Parser): byte = match {
    self.*.position < self.*.input.length => self.*.input.bytes()[self.*.position],
    else => 0,
};

item skip(self: &Parser): unit = { self.*.position += 1; };

item takeWhile[source](self: &Parser[source], isPart: *(character: byte) => boolean): text -> source = {
    val start = self.*.position;
    while isPart(self.*.peek()) { self.*.skip(); }
    return self.*.input[start..self.*.position];
};

item takeName[source](self: &Parser[source]): text -> source ! SyntaxError = {
    val name = self.*.takeWhile(*isLetter);
    if name.length == 0 { return .Unexpected(self.*.position); }
    return name;
};

item parseAtom[source](parser: &Parser[source], arena: *Arena): *Expression[new arena.*, source] -> new arena.* ! SyntaxError = {
    val line = parser.*.line;
    if isDigit(parser.*.peek()) {
        return try arena.*.create(Expression { form = Form.Number(try parser.*.takeWhile(*isDigit).toInt()), line = line });
    }
    val name = try parser.*.takeName();
    if parser.*.peek() != '(' {
        return try arena.*.create(Expression { form = Form.Name(name), line = line });
    }
    parser.*.skip();
    val argument = try parseSum(&parser.*, arena);
    parser.*.skip();
    return try arena.*.create(Expression { form = Form.Call(.{ callee = name, argument = argument }), line = line });
};

item parseSum[source](parser: &Parser[source], arena: *Arena): *Expression[new arena.*, source] -> new arena.* ! SyntaxError = {
    var sum = try parseAtom(&parser.*, arena);
    while parser.*.peek() == '+' {
        parser.*.skip();
        val right = try parseAtom(&parser.*, arena);
        sum = try arena.*.create(Expression { form = Form.Add(.{ left = sum, right = right }), line = parser.*.line });
    }
    return sum;
};

// Adds up two numbers. All other nodes stay as they are, so the result can be an old node or a new one.
item simplify[nodes, source](expression: *Expression[nodes, source] -> nodes, arena: *Arena -> nodes): *Expression[nodes, source] -> nodes ! OutOfMemory = {
    match expression.*.form {
        Add(pair) => {
            val left = try simplify(pair.*.left, arena);
            val right = try simplify(pair.*.right, arena);
            val form = match { left.*.form is Number(a) and right.*.form is Number(b) => Form.Number(a.* + b.*), else => Form.Add(.{ left = left, right = right }) };
            return try arena.*.create(Expression { form = form, line = expression.*.line });
        }
        else => return expression,
    }
};

item countNames(expression: *Expression): int = match expression.*.form {
    Number(_) => 0,
    Name(_) => 1,
    Add(pair) => countNames(pair.*.left) + countNames(pair.*.right),
    Call(call) => countNames(call.*.argument),
};
