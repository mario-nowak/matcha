explicit frees;
// The same parser, but the texts of the tree point into the input. Nothing is copied.
item Json[source] = moving union { Null: int, Boolean: int, Number: int, Text: []int -> source, Values: List<Json[source]>, Object: List<Member[source]> };
item Member[source] = moving structure { key: []int -> source; value: Json[source]; };
item Parser[source] = structure { input: []int -> source; position: int; };

item emptyMembers(source1: []int): List<Member[source1[_]]> = { return List(Member { key = source1, value = Json.Null(0) }); };

item peek(p1: *Parser): int = { return p1.*.input[p1.*.position]; };
item skip(p2: &Parser): unit = { p2.*.position = p2.*.position + 1; };
item skipWhitespace(p4: &Parser): unit = { while ? { skip(&p4.*); } };

item parseText[source](p5: &Parser[source]): []int -> source ! = {
    skip(&p5.*);
    while ? { skip(&p5.*); if ? { fail; } }
    return p5.*.input;
};

// Finding 1: a number holds no text, but the signature cannot say "points nowhere". So the arrow claims too much.
item parseNumber[source](p7: &Parser[source]): Json[source] ! = {
    val start1 = p7.*.position;
    while ? { skip(&p7.*); }
    if ? { fail; }
    return Json.Number(start1);
};

item parseList[source](p8: &Parser[source]): Json[source] ! = {
    skip(&p8.*);
    var values = List(Json.Null(0)); // The prototype has no empty list.
    errdefer free(values);
    while ? {
        skipWhitespace(&p8.*);
        append(values, try parseValue(&p8.*));
        if ? { fail; }
    }
    return Json.Values(values);
};

item parseMember[source](p9: &Parser[source]): Member[source] ! = {
    val key1 = try parseText(&p9.*);
    skipWhitespace(&p9.*);
    if ? { fail; }
    val value1 = try parseValue(&p9.*);
    return Member { key = key1, value = value1 };
};

item parseObject[source](p10: &Parser[source]): Json[source] ! = {
    skip(&p10.*);
    var members = emptyMembers(p10.*.input);
    errdefer free(members);
    while ? {
        skipWhitespace(&p10.*);
        append(members, try parseMember(&p10.*));
        if ? { fail; }
    }
    return Json.Object(members);
};

item parseValue[source](p11: &Parser[source]): Json[source] ! = {
    skipWhitespace(&p11.*);
    val character3 = peek(*p11.*);
    if ? { return try parseObject(&p11.*); }
    if ? { return try parseList(&p11.*); }
    if ? { return Json.Text(try parseText(&p11.*)); }
    if ? { return Json.Boolean(1); }
    if ? { fail; }
    return try parseNumber(&p11.*);
};

item parse(input1: []int): Json[input1[_]] ! = {
    var parser = Parser { input = input1, position = 0 };
    val json1 = try parseValue(&parser);
    errdefer free(json1);
    skipWhitespace(&parser);
    if ? { fail; }
    return json1;
};

item find(json3: *Json, name1: []int): *Json -> json3.* ! = {
    match json3.* {
        Null(n1) => { }
        Boolean(n2) => { }
        Number(n3) => { }
        Text(n4) => { }
        Values(n5) => { }
        Object(members2) => { for member2 in items(members2.*) { if ? { return *member2.*.value; } } }
    }
    fail;
    return json3;
};

// The title points into the input, not into the tree. So it can stay when the tree is freed.
item readTitle[source](json5: *Json[source], fallback: []int -> source): []int -> source = {
    match json5.* {
        Null(k1) => { }
        Boolean(k2) => { }
        Number(k3) => { }
        Text(text3) => { return text3.*; }
        Values(k5) => { }
        Object(k6) => { }
    }
    return fallback;
};

item setText[source](json4: &Json[source], text2: []int -> source): unit ! = {
    match &json4.* {
        Null(m1) => { }
        Boolean(m2) => { }
        Number(m3) => { }
        Text(m4) => { m4.* = text2; }
        Values(m5) => { for m6 in mutableItems(m5.*) { try setText(&m6.*, text2); } }
        Object(m7) => { for m8 in mutableItems(m7.*) { m8.*.key = text2; try setText(&m8.*.value, text2); } }
    }
};

item main(source: []int, name3: []int): unit ! = {
    var json7 = try parse(source);
    errdefer free(json7);
    val title1 = readTitle(try find(*json7, name3), name3);
    val length1 = title1[0];
    free(json7);
    val stillThere = title1[0];
};
item changeTexts(source2: []int, newText: []int): unit ! = {
    var json8 = try parse(source2);
    defer free(json8);
    try setText(&json8, newText);
};
item useTexts(): unit ! = {
    var text4 = List(1, 2, 3, 4, 5, 6, 7, 8);
    defer free(text4);
    val name4 = List(1);
    defer free(name4);
    try main(items(text4), items(name4));
    try changeTexts(items(text4), items(name4));
    append(text4, 9);
    val json9 = try parse(items(text4));
    val title2 = readTitle(*json9, items(name4));
    val first1 = title2[0];
    free(json9);
    append(text4, 9);
};
try useTexts();
