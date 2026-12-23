explicit frees;
// A syntax tree in an arena, as in a small compiler. The names in the tree point into the source text.
// An arena holds nothing that must be freed, so the tree uses linked nodes instead of lists.
item Byte = structure { code: int; };
item Expression = structure { form: Form; line: int; };
item Form = union { Number: int, Name: []Byte, Add: Pair, Call: Call };
item Pair = structure { left: *Expression; right: *Expression; };
item Call = structure { callee: []Byte; first: MaybeArgument; };
item MaybeArgument = union { NoArgument: int, SomeArgument: *Argument };
item Argument = structure { value: *Expression; next: MaybeArgument; };
item Statement = structure { target: []Byte; value: *Expression; next: MaybeStatement; };
item MaybeStatement = union { NoStatement: int, SomeStatement: *Statement };

item Parser = structure { source: []Byte; position: int; };
item skip(p1: &Parser): unit = { p1.*.position = p1.*.position + 1; };
item takeWord(p2: &Parser): []Byte -> p2.*.source[_] ! = {
    while ? { skip(&p2.*); if ? { fail; } }
    return p2.*.source;
};

item parseAtom(p3: &Parser, arena1: *Arena -> p3.*.source[_]): *Expression -> new arena1.* ! = {
    val line1 = p3.*.position;
    if ? { skip(&p3.*); return create(*arena1.*, Expression { form = Form.Number(1), line = line1 }); }
    val word1 = try takeWord(&p3.*);
    if ? {
        val first1 = try parseArguments(&p3.*, arena1);
        return create(*arena1.*, Expression { form = Form.Call(Call { callee = word1, first = first1 }), line = line1 });
    }
    return create(*arena1.*, Expression { form = Form.Name(word1), line = line1 });
};

item parseArguments(p4: &Parser, arena2: *Arena -> p4.*.source[_]): MaybeArgument -> arena2.* ! = {
    if ? { return MaybeArgument.NoArgument(0); }
    val value1 = try parseExpression(&p4.*, arena2);
    val rest1 = try parseArguments(&p4.*, arena2);
    return MaybeArgument.SomeArgument(create(*arena2.*, Argument { value = value1, next = rest1 }));
};

item parseExpression(p5: &Parser, arena3: *Arena -> p5.*.source[_]): *Expression -> new arena3.* ! = {
    var left1 = try parseAtom(&p5.*, arena3);
    while ? {
        skip(&p5.*);
        val right1 = try parseAtom(&p5.*, arena3);
        left1 = create(*arena3.*, Expression { form = Form.Add(Pair { left = left1, right = right1 }), line = p5.*.position });
    }
    return left1;
};

item parseProgram(p6: &Parser, arena4: *Arena -> p6.*.source[_]): MaybeStatement -> arena4.* ! = {
    if ? { return MaybeStatement.NoStatement(0); }
    val target1 = try takeWord(&p6.*);
    val value2 = try parseExpression(&p6.*, arena4);
    val rest2 = try parseProgram(&p6.*, arena4);
    return MaybeStatement.SomeStatement(create(*arena4.*, Statement { target = target1, value = value2, next = rest2 }));
};

// # A symbol table: a list of scopes, each with the declarations it knows. The names point into the source.

item Symbol = structure { name: []Byte; declaration: *Statement; };
item Scope = moving structure { symbols: List<Symbol>; depth: int; };

item declare(scope1: &Scope { symbols -> statement1.*, symbols -> statement1.*.target[_] }, statement1: *Statement): unit = {
    append(scope1.*.symbols, Symbol { name = statement1.*.target, declaration = statement1 });
};

// Finding 3: a signature cannot name what the elements of a list point to. So the arrow covers all references in the scope.
item lookUp(scope2: *Scope, name1: []Byte): *Statement -> scope2.*.* ! = {
    for symbol1 in items(scope2.*.symbols) { if ? { return symbol1.*.declaration; } }
    fail;
    val all1 = items(scope2.*.symbols);
    return all1[0].declaration;
};

// # Reading the tree

item countNames(expression1: *Expression): int = {
    match expression1.*.form {
        Number(number1) => { return 0; }
        Name(name2) => { return 1; }
        Add(pair1) => { return countNames(pair1.*.left) + countNames(pair1.*.right); }
        Call(call1) => { return countArguments(*call1.*.first); }
    }
    return 0;
};
item countArguments(argument1: *MaybeArgument): int = {
    match argument1.* {
        NoArgument(none1) => { return 0; }
        SomeArgument(some1) => { return countNames(some1.*.*.value) + countArguments(*some1.*.*.next); }
    }
    return 0;
};

item check(scope3: *Scope, expression2: *Expression): unit ! = {
    match expression2.*.form {
        Number(number2) => { }
        Name(name3) => { val found1 = try lookUp(scope3, name3.*); val line2 = found1.*.value.*.line; }
        Add(pair2) => { try check(scope3, pair2.*.left); try check(scope3, pair2.*.right); }
        Call(call2) => { try checkArguments(scope3, *call2.*.first); }
    }
};
item checkArguments(scope4: *Scope, argument2: *MaybeArgument): unit ! = {
    match argument2.* {
        NoArgument(none2) => { }
        SomeArgument(some2) => { try check(scope4, some2.*.*.value); try checkArguments(scope4, *some2.*.*.next); }
    }
};

// # Rewriting: replaces an addition of two numbers by one number. The old nodes stay in the arena.

item simplify(expression3: *Expression, arena5: *Arena -> expression3.*.*): *Expression -> arena5.*, expression3.* = {
    match expression3.*.form {
        Number(number3) => { }
        Name(name4) => { }
        Add(pair3) => {
            val left2 = simplify(pair3.*.left, arena5);
            val right2 = simplify(pair3.*.right, arena5);
            if ? { return create(*arena5.*, Expression { form = Form.Number(3), line = expression3.*.line }); }
            return create(*arena5.*, Expression { form = Form.Add(Pair { left = left2, right = right2 }), line = expression3.*.line });
        }
        Call(call3) => { }
    }
    return expression3;
};

// # All steps together

item checkStatements(first2: *MaybeStatement): unit ! = {
    match first2.* {
        NoStatement(none3) => { }
        SomeStatement(statement2) => {
            var scope5 = Scope { symbols = List(Symbol { name = statement2.*.*.target, declaration = statement2.* }), depth = 0 };
            defer free(scope5);
            var current1 = statement2.*;
            while ? {
                try check(*scope5, current1.*.value);
                declare(&scope5, current1);
                match current1.*.next {
                    NoStatement(none4) => { }
                    SomeStatement(next1) => { current1 = next1.*; }
                }
            }
        }
    }
};

item compile(source1: []Byte): int ! = {
    val arena6 = Arena { used = 0 };
    defer free(arena6);
    var parser1 = Parser { source = source1, position = 0 };
    val program1 = try parseProgram(&parser1, *arena6);
    try checkStatements(*program1);
    var count1 = 0;
    match program1 {
        NoStatement(none5) => { }
        SomeStatement(statement3) => {
            val simple1 = simplify(statement3.*.*.value, *arena6);
            count1 = countNames(simple1) + countNames(statement3.*.*.value);
        }
    }
    return count1;
};
item run(): unit ! = {
    var text1 = List(Byte { code = 1 }, Byte { code = 2 });
    defer free(text1);
    val count2 = try compile(items(text1));
    append(text1, Byte { code = count2 });
};
try run();

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
