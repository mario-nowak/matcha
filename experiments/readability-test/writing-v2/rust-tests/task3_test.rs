// Round 2, task 3. The writer's file is included here. `check-rust.sh --round 2` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task3_tests {
    use super::*;

    #[test]
    fn calls_the_closure_with_1_and_then_2_when_calling_twice() {
        let mut arguments = Vec::new();

        call_twice(&mut |amount: i32| arguments.push(amount));

        assert_eq!(arguments, vec![1, 2]);
    }

    #[test]
    fn adds_3_to_the_counter_when_adding_twice() {
        let mut count = 10;

        add_twice(&mut count);

        assert_eq!(count, 13);
    }

    #[test]
    fn calls_the_getter_twice_and_gives_back_the_second_reference_when_getting_the_latest() {
        let first = 1;
        let second = 2;
        let calls = std::cell::Cell::new(0);
        let getter = || {
            calls.set(calls.get() + 1);
            if calls.get() == 1 { &first } else { &second }
        };

        let result = latest(&getter);

        assert_eq!(calls.get(), 2);
        assert!(std::ptr::eq(result, &second));
    }

    #[test]
    fn lets_the_counter_be_written_when_getting_the_latest_and_the_result_is_no_longer_used() {
        let mut count = 10;
        add_twice(&mut count);
        let reader = || &count;
        let seen = latest(&reader);
        assert!(std::ptr::eq(seen, &count));
        let value = *seen;

        count = 0;

        assert_eq!(value, 13);
        assert_eq!(count, 0);
    }
}
