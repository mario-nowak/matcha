item Expression = structure { form: Form; line: int; };
item Form = union {
    Number: int,
    Name: text,
    Add: Pair,
    Call: Call,
};
item Pair = structure { left: *Expression; right: *Expression; };
item Call = structure { callee: text; argument: *Expression; };
item SyntaxError = error { Unexpected: int, OutOfMemory };

item Parser = structure { source: text; position: int; line: int; };

item peek(self: *Parser): byte = match {
    self.*.position < self.*.source.length => self.*.source.bytes()[self.*.position],
    else => 0,
};

item skip(self: &Parser): unit = { self.*.position += 1; };

item takeWhile(self: &Parser, isPart: *(character: byte) => boolean): text -> self.*.source[_] = {
    val start = self.*.position;
    while isPart(self.*.peek()) { self.*.skip(); }
    return self.*.source[start..self.*.position];
};

item takeName(self: &Parser): text -> self.*.source[_] ! SyntaxError = {
    val name = self.*.takeWhile(*isLetter);
    if name.length == 0 { return .Unexpected(self.*.position); }
    return name;
};

// Every new node may keep a text from the source.
item parseAtom(parser: &Parser, arena: *Arena): *Expression { Form.Name -> parser.*.source[_], Call.callee -> parser.*.source[_] } -> new arena.* ! SyntaxError = {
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

item parseSum(parser: &Parser, arena: *Arena): *Expression { Form.Name -> parser.*.source[_], Call.callee -> parser.*.source[_] } -> new arena.* ! SyntaxError = {
    var sum = try parseAtom(&parser.*, arena);
    while parser.*.peek() == '+' {
        parser.*.skip();
        val right = try parseAtom(&parser.*, arena);
        sum = try arena.*.create(Expression { form = Form.Add(.{ left = sum, right = right }), line = parser.*.line });
    }
    return sum;
};

// Adds up two numbers. All other nodes stay as they are, so the result can be an old node or a new one.
item simplify(expression: *Expression, arena: *Arena): *Expression { Pair.left -> expression.*.*, Pair.right -> expression.*.* } -> new arena.*, expression.* ! OutOfMemory = {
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
