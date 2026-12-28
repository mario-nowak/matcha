// Accepted: `advance` changes only the parser. The tokens are behind a read slice.
item Parser[place] = moving structure { tokens: []int -> place; position: int; };
item advance(parser: &Parser): *int -> parser.*.tokens.* = { parser.*.position = parser.*.position + 1; return *parser.*.tokens[parser.*.position]; };
val text = List(1, 2, 3);
var p1 = Parser { tokens = items(text), position = 0 };
val first = advance(&p1);
val second = advance(&p1);
val sum = first.* + second.*;
