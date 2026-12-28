item Token = structure { start: *int; end: *int; };
item Slot = structure { at: *int; };
item Lexed = structure { token: Token; slot: Slot; };
item lex(input: []int, buffer: []int): Lexed { token -> input[_], slot -> buffer[_] } = {
    val token = Token { start = *input[0], end = *input[2] };
    return Lexed { token = token, slot = Slot { at = *buffer[0] } };
};
var text = List(1, 2, 3);
var scratch = List(10);
val lexed = lex(items(text), items(scratch));
val firstSlot = lexed.slot.at.*;
append(scratch, 20);
val firstSum = lexed.token.start.* + lexed.token.end.*;
val again = lex(items(text), items(scratch));
val secondSum = again.token.start.* + again.token.end.*;
append(text, 4);
val secondSlot = again.slot.at.*;
