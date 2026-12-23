item Parser[source] = structure { tokens: []int -> source; position: int; };

item next[source](parser: &Parser[source]): *int -> source = {
    parser.*.position += 1;
    return *parser.*.tokens[parser.*.position];
};

val numbers = [1, 2, 3];
var parser = Parser { tokens = numbers[..], position = 0 };
val first = next(&parser);
val second = next(&parser);
val sum = first.* + second.*;
