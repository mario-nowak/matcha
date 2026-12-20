// Task 1. The writer's file is included here. `check-rust.sh` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task1_tests {
    use super::*;

    #[test]
    fn returns_the_first_element_of_the_first_list_when_it_is_longer() {
        let first = vec![1, 2, 3];
        let second = vec![4, 5];

        let chosen = first_of_longer(&first, &second);

        assert_eq!(*chosen, 1);
        assert!(std::ptr::eq(chosen, &first[0]));
    }

    #[test]
    fn returns_the_first_element_of_the_second_list_when_it_is_longer() {
        let first = vec![1];
        let second = vec![4, 5];

        let chosen = first_of_longer(&first, &second);

        assert_eq!(*chosen, 4);
        assert!(std::ptr::eq(chosen, &second[0]));
    }

    #[test]
    fn returns_the_first_element_of_the_first_list_when_both_have_the_same_length() {
        let first = vec![7, 8];
        let second = vec![4, 5];

        let chosen = first_of_longer(&first, &second);

        assert!(std::ptr::eq(chosen, &first[0]));
    }

    #[test]
    fn lets_both_lists_grow_when_the_result_is_no_longer_used() {
        let mut first = vec![1, 2, 3];
        let mut second = vec![4, 5];
        let chosen = first_of_longer(&first, &second);
        let value = *chosen;

        first.push(6);
        second.push(7);

        assert_eq!(value, 1);
        assert_eq!(first.len() + second.len(), 7);
    }
}
