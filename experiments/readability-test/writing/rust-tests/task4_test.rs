// Task 4. The writer's file is included here. `check-rust.sh` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task4_tests {
    use super::*;

    #[test]
    fn adds_one_to_the_target_when_bumping_a_shared_counter() {
        let mut hits = 5;
        let mut shared = Counter::Shared(&mut hits);
        bump(&mut shared);
        bump(&mut shared);

        let result = hits;

        assert_eq!(result, 7);
    }

    #[test]
    fn adds_one_to_the_payload_when_bumping_an_own_counter() {
        let mut own = Counter::Own(1);

        bump(&mut own);

        match own {
            Counter::Own(count) => assert_eq!(count, 2),
            Counter::Shared(_) => panic!("bump changed the case"),
        }
    }
}
