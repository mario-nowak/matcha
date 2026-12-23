item Token = structure { start: *int; end: *int; };
item Slot = structure { at: *int; };
item Lexed = structure { token: Token; slot: Slot; };
item lex(input: []int, buffer: []int): Lexed { token -> input[_], slot -> buffer[_] } = {
    return Lexed {
        token = Token { start = *input[0], end = *input[2] },
        slot = Slot { at = *buffer[0] }
    };
};

var source = List(1, 2, 3);
var buffer = List(10);
val firstLexed = lex(items(source), items(buffer));
val firstSlotValue = firstLexed.slot.at.*;
append(buffer, 20);
val firstSum = firstLexed.token.start.* + firstLexed.token.end.*;
val secondLexed = lex(items(source), items(buffer));
val secondSum = secondLexed.token.start.* + secondLexed.token.end.*;
append(source, 4);
val secondSlotValue = secondLexed.slot.at.*;
