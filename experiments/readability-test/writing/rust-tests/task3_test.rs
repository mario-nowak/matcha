// Task 3. The arena and the writer's file are included here. `check-rust.sh` sets WRITER_FILE to its absolute path.
include!("arena.rs");
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task3_tests {
    use super::*;

    #[test]
    fn sums_the_root_value_and_the_four_leaves_when_building_one_tree() {
        let arena = Arena::new();
        let tree = build_tree(&arena);

        let sum = sum_tree(tree);

        assert_eq!(sum, 10);
    }

    #[test]
    fn changes_only_the_first_tree_when_building_two_trees_in_one_arena_and_writing_the_first_root() {
        let arena = Arena::new();
        let first = build_tree(&arena);
        let second = build_tree(&arena);

        first.value = 5;

        assert_eq!(sum_tree(second), 10);
        assert_eq!(sum_tree(first), 15);
    }
}
