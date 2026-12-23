item Parser = structure { text: []int; position: int; };
item next(parser: &Parser): *int -> parser.*.text[_] = {
    parser.*.position = parser.*.position + 1;
    return *parser.*.text[parser.*.position];
};
val source = List(1, 2, 3);
var parser1 = Parser { text = items(source), position = 0 };
val first = next(&parser1);
val second = next(&parser1);
val sum = first.* + second.*;
