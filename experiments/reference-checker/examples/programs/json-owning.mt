explicit frees;
// The JSON parser of `matcha-compiler/examples/todo-api-round-trip/json.mt`. The tree owns all its texts.
// `[]int` stands for a text, and `List<int>` for a string. `?` stands for each condition on a character.
item Json = moving union { Null: int, Boolean: int, Number: int, Text: List<int>, Values: List<Json>, Object: List<Member> };
item Member = moving structure { key: List<int>; value: Json; };
item Parser[source] = structure { input: []int -> source; position: int; };

// The prototype has no empty list.
item emptyText(): List<int> = { return List(0); };
item emptyValues(): List<Json> = { return List(Json.Null(0)); };
item emptyMembers(): List<Member> = { return List(Member { key = emptyText(), value = Json.Null(0) }); };

item peek(p1: *Parser): int = { return p1.*.input[p1.*.position]; };
item skip(p2: &Parser): unit = { p2.*.position = p2.*.position + 1; };
item takeNext(p3: &Parser): int = {
    val character1 = peek(*p3.*);
    skip(&p3.*);
    return character1;
};
item skipWhitespace(p4: &Parser): unit = { while ? { skip(&p4.*); } };

item parseText(p5: &Parser): List<int> ! = {
    skip(&p5.*);
    var content = emptyText();
    errdefer free(content);
    while ? {
        val character2 = takeNext(&p5.*);
        if ? { return content; }
        if ? { fail; }
        append(content, character2);
    }
    return content;
};

item expectKeyword(p6: &Parser, keyword: []int): unit ! = {
    if ? { fail; }
    p6.*.position = p6.*.position + keyword[0];
};

item parseNumber(p7: &Parser): Json ! = {
    val start1 = p7.*.position;
    while ? { skip(&p7.*); }
    if ? { fail; }
    return Json.Number(start1);
};

item parseList(p8: &Parser): Json ! = {
    skip(&p8.*);
    var values = emptyValues();
    errdefer free(values);
    while ? {
        skipWhitespace(&p8.*);
        append(values, try parseValue(&p8.*));
        if ? { fail; }
    }
    return Json.Values(values);
};

item parseMember(p9: &Parser): Member ! = {
    val key1 = try parseText(&p9.*);
    errdefer free(key1);
    skipWhitespace(&p9.*);
    if ? { fail; }
    val value1 = try parseValue(&p9.*);
    return Member { key = key1, value = value1 };
};

item parseObject(p10: &Parser): Json ! = {
    skip(&p10.*);
    var members = emptyMembers();
    errdefer free(members);
    while ? {
        skipWhitespace(&p10.*);
        append(members, try parseMember(&p10.*));
        if ? { fail; }
    }
    return Json.Object(members);
};

item parseValue(p11: &Parser): Json ! = {
    skipWhitespace(&p11.*);
    val character3 = peek(*p11.*);
    if ? { return try parseObject(&p11.*); }
    if ? { return try parseList(&p11.*); }
    if ? { return Json.Text(try parseText(&p11.*)); }
    if ? { return Json.Boolean(1); }
    if ? { fail; }
    return try parseNumber(&p11.*);
};

item parse(input1: []int): Json ! = {
    var parser = Parser { input = input1, position = 0 };
    val json1 = try parseValue(&parser);
    errdefer free(json1);
    skipWhitespace(&parser);
    if ? { fail; }
    return json1;
};

// # Writing

item writeQuoted(out1: &List<int>, content2: []int): unit = {
    append(out1.*, 34);
    for byte1 in content2 { append(out1.*, byte1.*); }
    append(out1.*, 34);
};

item write(out2: &List<int>, json2: *Json): unit = {
    match json2.* {
        Null(none1) => { append(out2.*, 0); }
        Boolean(flag) => { append(out2.*, flag.*); }
        Number(number) => { append(out2.*, number.*); }
        Text(text1) => { writeQuoted(&out2.*, items(text1.*)); }
        Values(values1) => { for value2 in items(values1.*) { write(&out2.*, value2); } }
        Object(members1) => {
            for member1 in items(members1.*) {
                writeQuoted(&out2.*, items(member1.*.key));
                write(&out2.*, *member1.*.value);
            }
        }
    }
};

// # Using the tree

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

item findToChange(json4: &Json, name2: []int): &Json -> json4.* ! = {
    match &json4.* {
        Null(m1) => { }
        Boolean(m2) => { }
        Number(m3) => { }
        Text(m4) => { }
        Values(m5) => { }
        Object(members3) => { for member3 in mutableItems(members3.*) { if ? { return &member3.*.value; } } }
    }
    fail;
    return json4;
};

item copyText(text2: []int): List<int> = {
    var copy1 = emptyText();
    for byte2 in text2 { append(copy1, byte2.*); }
    return copy1;
};

item Todo = moving structure { title: List<int>; done: int; };
item readTitle(json5: *Json): List<int> ! = {
    match json5.* {
        Null(k1) => { }
        Boolean(k2) => { }
        Number(k3) => { }
        Text(text3) => { return copyText(items(text3.*)); }
        Values(k5) => { }
        Object(k6) => { }
    }
    fail;
    return emptyText();
};
item toTodo(json6: *Json, titleName: []int): Todo ! = {
    val title1 = try readTitle(try find(json6, titleName));
    return Todo { title = title1, done = 0 };
};

item main(source: []int, name3: []int): unit ! = {
    var json7 = try parse(source);
    defer free(json7);
    val todo = try toTodo(*json7, name3);
    defer free(todo);
    val done1 = try findToChange(&json7, name3);
    val old1 = replace(&done1.*, Json.Boolean(1));
    free(old1);
    var out3 = emptyText();
    defer free(out3);
    write(&out3, *json7);
};
val text4 = List(1, 2, 3, 4, 5, 6, 7, 8);
defer free(text4);
val name4 = List(1);
defer free(name4);
try main(items(text4), items(name4));
