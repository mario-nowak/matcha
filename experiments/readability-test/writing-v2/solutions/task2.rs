pub struct Token<'input> {
    pub start: &'input i32,
    pub end: &'input i32,
}

pub struct Slot<'buffer> {
    pub at: &'buffer i32,
}

pub struct Lexed<'input, 'buffer> {
    pub token: Token<'input>,
    pub slot: Slot<'buffer>,
}

pub fn lex<'input, 'buffer>(input: &'input [i32], buffer: &'buffer [i32]) -> Lexed<'input, 'buffer> {
    Lexed { token: Token { start: &input[0], end: &input[2] }, slot: Slot { at: &buffer[0] } }
}

fn main() {
    let mut text = vec![1, 2, 3];
    let mut scratch = vec![10];
    // Rust ends a borrow per variable, not per field, so the fields go into separate variables.
    let Lexed { token, slot } = lex(&text, &scratch);
    let first_slot = *slot.at;
    scratch.push(20);
    let first_sum = *token.start + *token.end;
    let Lexed { token: again_token, slot: again_slot } = lex(&text, &scratch);
    let second_sum = *again_token.start + *again_token.end;
    text.push(4);
    let second_slot = *again_slot.at;
    println!("{first_slot} {first_sum} {second_sum} {second_slot}");
}
