// Rejected: `bad` returns an element of the old tokens, and the caller then changes that list.
item Parser[place] = moving structure { tokens: []int -> place; position: int; };
item reset[place](p: &Parser[place], other: []int -> place): unit = { p.*.tokens = other; };
item bad[place](q: &Parser[place], fresh: []int -> place): *int -> q.*.tokens.* = {
    val token = *q.*.tokens[0];
    reset(&q.*, fresh);
    return token;
};
var one = List(1);
val two = List(2);
var parser = Parser { tokens = items(one), position = 0 };
val t = bad(&parser, items(two));
append(one, 5);
val v = t.*;
