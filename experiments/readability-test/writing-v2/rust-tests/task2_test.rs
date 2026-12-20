// Round 2, task 2. The writer's file is included here. `check-rust.sh --round 2` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task2_tests {
    use super::*;

    #[test]
    fn points_into_the_input_and_the_buffer_when_lexing() {
        let input = vec![1, 2, 3];
        let buffer = vec![10];

        let lexed = lex(&input, &buffer);

        assert!(std::ptr::eq(lexed.token.start, &input[0]));
        assert!(std::ptr::eq(lexed.token.end, &input[2]));
        assert!(std::ptr::eq(lexed.slot.at, &buffer[0]));
    }

    #[test]
    fn lets_the_buffer_grow_when_lexing_and_the_token_is_still_used() {
        let input = vec![1, 2, 3];
        let mut buffer = vec![10];
        let Lexed { token, slot } = lex(&input, &buffer);
        let slot_value = *slot.at;

        buffer.push(20);

        assert_eq!(slot_value, 10);
        assert_eq!(*token.start + *token.end, 4);
        assert_eq!(buffer, vec![10, 20]);
    }

    #[test]
    fn lets_the_input_grow_when_lexing_and_the_slot_is_still_used() {
        let mut input = vec![1, 2, 3];
        let buffer = vec![10];
        let Lexed { token, slot } = lex(&input, &buffer);
        let sum = *token.start + *token.end;

        input.push(4);

        assert_eq!(sum, 4);
        assert_eq!(*slot.at, 10);
        assert_eq!(input, vec![1, 2, 3, 4]);
    }
}
