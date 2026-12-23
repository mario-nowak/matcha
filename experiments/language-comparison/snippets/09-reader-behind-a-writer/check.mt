item Parser[source] = structure { text: []int -> source; position: int; };
item next[source](parser: &Parser[source]): *int -> source = {
    parser.*.position = parser.*.position + 1;
    return *parser.*.text[parser.*.position];
};
val numbers = List(1, 2, 3);
var parser1 = Parser { text = items(numbers), position = 0 };
val first = next(&parser1);
val second = next(&parser1);
val sum = first.* + second.*;
