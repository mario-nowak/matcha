// Round 2, task 4. The writer's file is included here. `check-rust.sh --round 2` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task4_tests {
    use super::*;

    #[test]
    fn stores_the_value_after_the_old_references_when_keeping_a_value_above_the_limit() {
        let mut low = 1;
        let mut high = 5;
        let high_address: *const i32 = &high;
        let limit = 3;
        let mut kept: Vec<&mut i32> = vec![&mut low];

        keep_if_above(&mut kept, &mut high, &limit);

        assert_eq!(kept.len(), 2);
        assert!(std::ptr::eq(&*kept[1], high_address));
    }

    #[test]
    fn stores_nothing_when_keeping_a_value_that_is_not_above_the_limit() {
        let mut low = 1;
        let mut equal = 3;
        let limit = 3;
        let mut kept: Vec<&mut i32> = vec![&mut low];

        keep_if_above(&mut kept, &mut equal, &limit);

        assert_eq!(kept.len(), 1);
    }

    #[test]
    fn lets_the_limit_be_written_when_keeping_a_value_and_the_list_is_still_used() {
        let mut low = 1;
        let mut high = 5;
        let mut threshold = 3;
        let mut kept: Vec<&mut i32> = vec![&mut low];
        keep_if_above(&mut kept, &mut high, &threshold);

        threshold = 10;
        for target in kept.iter_mut() {
            **target += 1;
        }

        assert_eq!(threshold, 10);
        assert_eq!(low + high, 8);
    }
}
