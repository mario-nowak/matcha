// Task 5. The tracked value and the writer's file are included here. `check-rust.sh` sets WRITER_FILE to its absolute path.
include!("tracked.rs");
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task5_tests {
    use super::*;

    #[test]
    fn returns_both_boxes_when_no_step_fails() {
        let pair = match make_pair(0) {
            Ok(pair) => pair,
            Err(_) => panic!("make_pair failed although no step fails"),
        };

        let sum = pair.first.value() + pair.second.value();

        assert_eq!(sum, 3);
        assert_eq!(Tracked::live(), 2);
        drop(pair);
        assert_eq!(Tracked::live(), 0);
    }

    #[test]
    fn frees_the_first_box_when_the_step_after_the_first_allocation_fails() {
        let result = make_pair(1);

        assert!(result.is_err());
        assert_eq!(Tracked::live(), 0);
    }

    #[test]
    fn frees_both_boxes_when_the_step_after_the_second_allocation_fails() {
        let result = make_pair(2);

        assert!(result.is_err());
        assert_eq!(Tracked::live(), 0);
    }
}
