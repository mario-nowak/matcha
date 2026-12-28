struct Token<'input> {
    start: &'input i32,
    end: &'input i32,
}

struct Slot<'buffer> {
    at: &'buffer i32,
}

struct Lexed<'input, 'buffer> {
    token: Token<'input>,
    slot: Slot<'buffer>,
}

fn lex<'input, 'buffer>(input: &'input [i32], buffer: &'buffer [i32]) -> Lexed<'input, 'buffer> {
    Lexed {
        token: Token { start: &input[0], end: &input[2] },
        slot: Slot { at: &buffer[0] },
    }
}

fn main() {
    let mut input = vec![1, 2, 3];
    let mut buffer = vec![10];
    let Lexed { token: first_token, slot: first_slot } = lex(&input, &buffer);
    let first_slot_value = *first_slot.at;
    buffer.push(20);
    let first_sum = *first_token.start + *first_token.end;
    let Lexed { token: second_token, slot: second_slot } = lex(&input, &buffer);
    let second_sum = *second_token.start + *second_token.end;
    input.push(4);
    let second_slot_value = *second_slot.at;
    println!("{} {} {} {}", first_slot_value, first_sum, second_sum, second_slot_value);
}
