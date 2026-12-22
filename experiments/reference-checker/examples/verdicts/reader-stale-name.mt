// Rejected: `bad` returns an element of the old tokens, and the caller then changes that list.
item Parser = moving structure { tokens: []int; position: int; };
item reset(p: &Parser { tokens -> other.* }, other: []int): unit = { p.*.tokens = other; };
item bad(q: &Parser { tokens -> fresh.* }, fresh: []int): *int -> q.*.tokens.* = {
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
