explicit frees;
// A syntax tree in an arena, as in a small compiler. The names in the tree point into the source text.
// `nodes` stands for the places of the nodes, and `source` for the text.
// An arena holds nothing that must be freed, so the tree uses linked nodes instead of lists.
item Byte = structure { code: int; };
item Expression[nodes, source] = structure { form: Form[nodes, source]; line: int; };
item Form[nodes, source] = union { Number: int, Name: []Byte -> source, Add: Pair[nodes, source], Call: Call[nodes, source] };
item Pair[nodes, source] = structure { left: *Expression[nodes, source] -> nodes; right: *Expression[nodes, source] -> nodes; };
item Call[nodes, source] = structure { callee: []Byte -> source; first: MaybeArgument[nodes, source]; };
item MaybeArgument[nodes, source] = union { NoArgument: int, SomeArgument: *Argument[nodes, source] -> nodes };
item Argument[nodes, source] = structure { value: *Expression[nodes, source] -> nodes; next: MaybeArgument[nodes, source]; };
item Statement[nodes, source] = structure { target: []Byte -> source; value: *Expression[nodes, source] -> nodes; next: MaybeStatement[nodes, source]; };
item MaybeStatement[nodes, source] = union { NoStatement: int, SomeStatement: *Statement[nodes, source] -> nodes };

item Parser[source] = structure { text: []Byte -> source; position: int; };
item skip(p1: &Parser): unit = { p1.*.position = p1.*.position + 1; };
item takeWord[source](p2: &Parser[source]): []Byte -> source ! = {
    while ? { skip(&p2.*); if ? { fail; } }
    return p2.*.text;
};

item parseAtom[source](p3: &Parser[source], arena1: *Arena): *Expression[new arena1.*, source] -> new arena1.* ! = {
    val line1 = p3.*.position;
    if ? { skip(&p3.*); return create(*arena1.*, Expression { form = Form.Number(1), line = line1 }); }
    val word1 = try takeWord(&p3.*);
    if ? {
        val first1 = try parseArguments(&p3.*, arena1);
        return create(*arena1.*, Expression { form = Form.Call(Call { callee = word1, first = first1 }), line = line1 });
    }
    return create(*arena1.*, Expression { form = Form.Name(word1), line = line1 });
};

item parseArguments[source](p4: &Parser[source], arena2: *Arena): MaybeArgument[new arena2.*, source] ! = {
    if ? { return MaybeArgument.NoArgument(0); }
    val value1 = try parseExpression(&p4.*, arena2);
    val rest1 = try parseArguments(&p4.*, arena2);
    return MaybeArgument.SomeArgument(create(*arena2.*, Argument { value = value1, next = rest1 }));
};

item parseExpression[source](p5: &Parser[source], arena3: *Arena): *Expression[new arena3.*, source] -> new arena3.* ! = {
    var left1 = try parseAtom(&p5.*, arena3);
    while ? {
        skip(&p5.*);
        val right1 = try parseAtom(&p5.*, arena3);
        left1 = create(*arena3.*, Expression { form = Form.Add(Pair { left = left1, right = right1 }), line = p5.*.position });
    }
    return left1;
};

item parseProgram[source](p6: &Parser[source], arena4: *Arena): MaybeStatement[new arena4.*, source] ! = {
    if ? { return MaybeStatement.NoStatement(0); }
    val target1 = try takeWord(&p6.*);
    val value2 = try parseExpression(&p6.*, arena4);
    val rest2 = try parseProgram(&p6.*, arena4);
    return MaybeStatement.SomeStatement(create(*arena4.*, Statement { target = target1, value = value2, next = rest2 }));
};

// # A symbol table: a list of scopes, each with the declarations it knows. The names point into the source.

item Symbol[nodes, source] = structure { name: []Byte -> source; declaration: *Statement[nodes, source] -> nodes; };
item Scope[nodes, source] = moving structure { symbols: List<Symbol[nodes, source]>; depth: int; };

item declare[nodes, source](scope1: &Scope[nodes, source], statement1: *Statement[nodes, source] -> nodes): unit = {
    append(scope1.*.symbols, Symbol { name = statement1.*.target, declaration = statement1 });
};

item lookUp[nodes, source](scope2: *Scope[nodes, source], name1: []Byte): *Statement[nodes, source] -> nodes ! = {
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

// The result is an old node or a new one. So the arena belongs to `nodes` too.
item simplify[nodes, source](expression3: *Expression[nodes, source] -> nodes, arena5: *Arena -> nodes): *Expression[nodes, source] -> nodes = {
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
    var parser1 = Parser { text = source1, position = 0 };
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

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
