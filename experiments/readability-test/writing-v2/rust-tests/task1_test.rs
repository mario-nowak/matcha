// Round 2, task 1. The writer's file is included here. `check-rust.sh --round 2` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task1_tests {
    use super::*;

    #[test]
    fn writes_into_the_first_element_above_the_limit_when_finding_or_appending() {
        let mut values = vec![1, 5, 9];

        *find_or_append(&mut values, 4, 20) += 100;

        assert_eq!(values, vec![1, 105, 9]);
    }

    #[test]
    fn points_at_the_element_in_the_list_when_finding_or_appending_and_an_element_is_above_the_limit() {
        let mut values = vec![1, 5, 9];

        let found: *const i32 = find_or_append(&mut values, 6, 20);

        assert!(std::ptr::eq(found, &values[2]));
    }

    #[test]
    fn appends_and_writes_into_the_new_element_when_finding_or_appending_and_no_element_is_above_the_limit() {
        let mut values = vec![1, 5, 9];

        *find_or_append(&mut values, 100, 7) += 1;

        assert_eq!(values, vec![1, 5, 9, 8]);
    }

    #[test]
    fn points_at_the_new_last_element_when_finding_or_appending_and_no_element_is_above_the_limit() {
        let mut values = vec![1, 5, 9];

        let added: *const i32 = find_or_append(&mut values, 100, 7);

        assert!(std::ptr::eq(added, values.last().unwrap()));
    }

    #[test]
    fn appends_to_an_empty_list_when_finding_or_appending() {
        let mut values: Vec<i32> = Vec::new();

        *find_or_append(&mut values, 0, 3) += 1;

        assert_eq!(values, vec![4]);
    }

    #[test]
    fn lets_the_list_grow_when_finding_or_appending_twice_and_the_results_are_no_longer_used() {
        let mut values = vec![1, 5, 9];
        let found = find_or_append(&mut values, 4, 20);
        *found += 100;
        let added = find_or_append(&mut values, 200, 7);
        *added += 1;

        values.push(30);

        assert_eq!(values, vec![1, 105, 9, 8, 30]);
    }
}
