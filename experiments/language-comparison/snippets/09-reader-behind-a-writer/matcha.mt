item Parser = structure { tokens: []int; position: int; };

item next(parser: &Parser): *int -> parser.*.tokens[_] = {
    parser.*.position += 1;
    return *parser.*.tokens[parser.*.position];
};

val source = [1, 2, 3];
var parser = Parser { tokens = source[..], position = 0 };
val first = next(&parser);
val second = next(&parser);
val sum = first.* + second.*;
