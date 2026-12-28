# Writing tasks

Five tasks that both languages can express. A writer gets the section "For every task", one task, and one language. A Matcha writer also gets `primer.md`. A Rust writer of task 3 also gets `rust-tests/arena.rs`, and a Rust writer of task 5 gets `rust-tests/tracked.rs`. Writers never see `solutions/` or the `rust-tests/taskN_test.rs` files.

## For every task

1. Write one file. In Matcha, write `taskN.mt`. In Rust, write `taskN.rs`.
2. The file holds the items that the task names, and a program that uses them:
   - In Matcha, the program is the statements at the top level of the file.
   - In Rust, the program is a function `main`. Do not write inner attributes such as `#![allow(...)]`, because the test includes the file.
3. Use the names that the task gives. Matcha names come first, Rust names second.
4. Check the file as often as you like:
   - Matcha: `scripts/check-matcha.sh taskN.mt`
   - Rust: `scripts/check-rust.sh taskN.rs N`
5. You are done when the checker accepts the program and the run finds no error.

## Task 1: the first element of the longer list

**Items.** A function `firstOfLonger` / `first_of_longer`. It borrows two lists of integers. Each list has at least one element. It gives back a reference to the first element of the longer list. If both lists have the same length, it uses the first list. The result must point into the list, not be a copy.

The small Matcha language cannot measure a list. In Matcha, decide which list is longer with an unknown condition.

**Program.**

1. Make a list with 1, 2, 3 and a list with 4, 5.
2. Call the function and read the integer through the result.
3. After that, append one element to each list.

**A correct result.** The value read is 1 in Rust. In Matcha, it is 1 or 4, depending on the condition. Both lists grow after the read.

## Task 2: a structure of references into a list

**Items.**

1. A structure `Point` with two integer fields `x` and `y`.
2. A structure `Corners` with two fields `low` and `high`. Each is a read reference to a point.
3. A function `cornersOf` / `corners_of`. It borrows a list of points with at least two points. It gives back a `Corners` whose `low` refers to the first point and whose `high` refers to the second point.
4. A function `sumX` / `sum_x`. It takes a read reference to a `Corners` and gives back the sum of the `x` values of both points.

**Program.**

1. Make a list with the points (1, 0) and (2, 0).
2. Make a `Corners` from the list, and compute the sum.
3. Append the point (10, 0) to the list. Then set `x` of the first point to 4.
4. Make a new `Corners` from the grown list, and compute the sum again.

**A correct result.** The first sum is 3, the second sum is 6. The fields refer to elements of the list. They are not copies and not indexes.

## Task 3: a tree in an arena

The tree has a fixed shape, because the small Matcha language has no recursive types.

**Items.**

1. A structure `Node` with two fields `left` and `right`. Each is a read reference to an integer.
2. A structure `Tree` with an integer field `value` and two fields `left` and `right`. Each is a read reference to a `Node`.
3. A function `buildTree` / `build_tree`. It takes an arena and builds one tree in it:
   - four integers 1, 2, 3 and 4 in the arena,
   - one node that refers to 1 and 2, and one node that refers to 3 and 4, both in the arena,
   - a tree with `value` 0 that refers to the two nodes, in the arena.

   It gives back a write reference to the tree. The result is always a new value in the arena: two calls never give back the same tree.
4. A function `sumTree` / `sum_tree`. It takes a read reference to a tree and gives back `value` plus the four integers.

**Program.**

1. Make an arena.
2. Build two trees in it.
3. After both are built, set `value` of the first tree to 5.
4. Sum each tree.
5. Free the arena at the end. In Matcha, use explicit frees. In Rust, let the arena drop.

**Rust.** The arena is given in `rust-tests/arena.rs`, which the test includes before your file. Do not copy it into your file. `Arena::new()` makes an arena. `arena.alloc(value)` moves the value into the arena and gives back a `&mut` reference that lives as long as the borrow of the arena. Values in the arena must be `Copy`.

**A correct result.** The first tree sums to 15, and the second tree sums to 10. The arena is freed once.

## Task 4: a union with a write through `match`

**Items.**

1. A union `Counter` with two cases. The case `Own` holds an integer. The case `Shared` holds a write reference to an integer somewhere else.
2. A function `bump`. It takes a write reference to a counter. For `Own`, it adds 1 to the integer in the counter. For `Shared`, it adds 1 to the integer that the reference points at. It uses `match`.

**Program.**

1. Make an integer with the value 5, and a `Shared` counter that refers to it.
2. Bump the counter twice. Then read the integer.
3. Make an `Own` counter with the value 1. Bump it once. Then read its value with `match`.

**A correct result.** The shared integer is 7. The own counter holds 2. The case of a counter never changes.

## Task 5: two boxes and cleanup on every error

**Items.**

1. A structure `Pair` with two fields `first` and `second`. Each owns one box on the heap. In Matcha, each box holds an integer. In Rust, each box holds a `Tracked` value from `rust-tests/tracked.rs`, which the test includes before your file. `Tracked::new(value)` makes one, and `tracked.value()` reads it.
2. A function `makePair` / `make_pair` that can fail. It does these steps in order:
   1. allocate a box with 1,
   2. run a check that may fail,
   3. allocate a box with 2,
   4. run a check that may fail,
   5. give back a `Pair` with both boxes.

   When a check fails, the function fails, and every box that it allocated so far is freed.
3. In Matcha, a check fails on an unknown condition, and the file uses explicit frees. In Rust, `make_pair` takes a number `fail_at`, and gives back a `Result`. The first check fails when `fail_at` is 1. The second check fails when `fail_at` is 2. With 0, nothing fails. The error type is your choice.

**Program.**

1. Call `makePair` / `make_pair` so that nothing fails. In Matcha, a failure at the top level ends the program, which is fine.
2. Add the values of both boxes.
3. Free the pair. In Rust, let it drop.

**A correct result.** The sum is 3. On every path, every box is freed exactly once: no leak, no double free.

## How we check it

### Matcha

`scripts/check-matcha.sh taskN.mt` does both checks:

1. The checker must print `checker: accepted`.
2. The interpreter runs the program once for every combination of up to 10 `?` outcomes (1,024 runs). It must print `interpreter: no violation on any path`. A violation is a use after free, a write while another reference is in use, a use after a move, a double free, or a leak.
3. A reviewer reads the program and the printed final values of top-level integers, and checks the task's correct result. The final values are those of the path where every `?` is false.

### Rust

`scripts/check-rust.sh taskN.rs N` does both checks. It takes the task number from the second argument, or from a file name that starts with `taskN`.

1. The script compiles `rust-tests/taskN_test.rs` as a library with `rustc --edition 2024`. That file includes the support code of the task, if any, and then the writer's file with `include!(env!("WRITER_FILE"))`. The script sets `WRITER_FILE` to the absolute path of the writer's file. `rustc` must accept it, and the script prints `rustc: accepted`. This step checks `main` too.
2. The script compiles the same file again with `rustc --test`, which adds the module of `#[test]` functions, and runs the tests. They must pass, and the script prints `tests: passed`. If the tests do not compile, the writer's names or types do not match the task.
3. A reviewer reads the program and checks that it uses references where the task says so, without `unsafe`, `clone`, `Rc`, `RefCell`, or indexes instead of references.

The tests per task:

| Task | The tests check |
|---|---|
| 1 | The result is the first element of the longer list, for each of the three cases, and points into that list. Both lists grow after the last use of the result. |
| 2 | Both sums. `low` and `high` point at the elements of the list. |
| 3 | One tree sums to 10. Two trees from one arena are both in use while the first one is written, and they sum to 15 and 10. |
| 4 | A shared counter bumped twice gives 7, and an own counter bumped once holds 2. |
| 5 | Success gives a sum of 3, and dropping the pair leaves no `Tracked` value alive. A failure at step 1 or at step 2 gives an error and leaves no `Tracked` value alive. |
