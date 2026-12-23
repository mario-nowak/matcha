item Token = structure { start: *int; end: *int; };
item Slot = structure { at: *int; };
item Lexed = structure { token: Token; slot: Slot; };
item lex(inputView: []int, bufferView: []int): Lexed { token -> inputView[_], slot -> bufferView[_] } = {
    return Lexed {
        token = Token { start = *inputView[0], end = *inputView[2] },
        slot = Slot { at = *bufferView[0] }
    };
};

var input = List(1, 2, 3);
var buffer = List(10);
val firstLexed = lex(items(input), items(buffer));
val firstSlotValue = firstLexed.slot.at.*;
append(buffer, 20);
val firstSum = firstLexed.token.start.* + firstLexed.token.end.*;
val secondLexed = lex(items(input), items(buffer));
val secondSum = secondLexed.token.start.* + secondLexed.token.end.*;
append(input, 4);
val secondSlotValue = secondLexed.slot.at.*;
