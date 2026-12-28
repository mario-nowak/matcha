# Writing tasks, round 2

Four tasks that both languages can express. They are harder than round 1: each one has a reference whose target depends on the path, on a field, on a closure, or on a parameter. A writer gets the section "For every task", one task, and one language. A Matcha writer also gets `primer.md`. Writers never see `solutions/` or `rust-tests/`.

## For every task

1. Write one file. In Matcha, write `taskN.mt`. In Rust, write `taskN.rs`.
2. The file holds the items that the task names, and a program that uses them:
   - In Matcha, the program is the statements at the top level of the file.
   - In Rust, the program is a function `main`. Do not write inner attributes such as `#![allow(...)]`, because the test includes the file.
3. Use the names that the task gives. Matcha names come first, Rust names second.
4. Do the steps of the program in the order that the task gives. The order is part of the task.
5. Check the file as often as you like:
   - Matcha: `scripts/check-matcha.sh taskN.mt`
   - Rust: `scripts/check-rust.sh --round 2 taskN.rs N`
6. You are done when the checker accepts the program and the run finds no error.

## Task 1: find or append

**Items.** A function `findOrAppend` / `find_or_append`. It takes a write reference to a list of integers. It gives back a write reference to the first element of the list that is greater than a limit. If no element is greater than the limit, it appends a new element to the list and gives back a write reference to that new element.

- In Rust, the function takes the list, the limit and the value of the new element, in this order. The list is a `Vec<i32>`.
- The small Matcha language cannot compare integers. In Matcha, the function takes the list and the value of the new element. It decides whether an element is greater than the limit with an unknown condition, and it has no limit parameter.

**Program.**

1. Make a list with 1, 5 and 9.
2. Call the function with the limit 4 and the new value 20. Add 100 to the element through the result.
3. Call the function with the limit 200 and the new value 7. Add 1 to the element through the result.
4. Append 30 to the list.
5. Read every element of the list.

**A correct result.** In Rust, the list holds 1, 105, 9, 8 and 30. In Matcha, the list depends on the conditions. When every condition is false, it holds 1, 5, 9, 120, 8 and 30. The result of the function always points into the list: it is not a copy, and the program writes the list through it.

## Task 2: tokens that borrow from their input

**Items.**

1. A structure `Token` with two fields `start` and `end`. Each is a read reference to an integer in an input list.
2. A structure `Slot` with one field `at`. It is a read reference to an integer in a buffer, which is a different list.
3. A structure `Lexed` with two fields: `token`, a `Token`, and `slot`, a `Slot`.
4. A function `lex`. It borrows an input list with at least three elements and a buffer with at least one element, in this order. It gives back a `Lexed`:
   - `token.start` refers to the first element of the input, and `token.end` to the third element of the input.
   - `slot.at` refers to the first element of the buffer.

   The signature must say which references come from the input and which come from the buffer, so that a caller can change one list while it still uses the references into the other.

**Program.**

1. Make an input list with 1, 2 and 3, and a buffer with 10.
2. Call `lex` with both lists. Read the integer that the slot refers to.
3. Append 20 to the buffer.
4. Add the two integers that the token from step 2 refers to.
5. Call `lex` again with both lists. Add the two integers that the new token refers to.
6. Append 4 to the input.
7. Read the integer that the new slot refers to.

**A correct result.** Both slot reads give 10, and both sums are 4. The program changes the buffer while it still uses the first token, and it changes the input while it still uses the second slot. The fields refer to elements of the lists. They are not copies and not indexes.

## Task 3: callbacks

**Items.**

1. A function `callTwice` / `call_twice`. It takes a closure that gets an integer, gives back nothing, and may change what it captured. It calls the closure with 1, then with 2.
2. A function `addTwice` / `add_twice`. It takes a write reference to a counter. It makes a closure that adds its argument to the counter through that write reference, and it passes the closure to `callTwice` / `call_twice`.
3. A function `latest`. It takes a closure that gets nothing, only reads what it captured, and gives back a read reference to an integer. It calls the closure twice and gives back the reference from the second call.

In Matcha, a closure is passed with `&` to `callTwice` and with `*` to `latest`. In Rust, the tests call `call_twice(&mut closure)` and `latest(&closure)`.

**Program.**

1. Make a counter with the value 10.
2. Call `addTwice` / `add_twice` with the counter.
3. Make a second closure that gives back a read reference to the counter. Call `latest` with it, and read the integer through the result.
4. After that, set the counter to 0.

**A correct result.** The integer read in step 3 is 13, and the counter is 0 at the end. The result of `latest` points at the counter. It is not a copy.

## Task 4: a function that stores a reference into a parameter

**Items.** A function `keepIfAbove` / `keep_if_above`. It takes three parameters, in this order:

1. a write reference to a list of write references to integers,
2. a write reference to an integer, the value,
3. a read reference to an integer, the limit.

If the value is greater than the limit, the function appends the write reference to the value to the list. Otherwise it changes nothing. It never stores the limit.

The small Matcha language cannot compare integers. In Matcha, the function decides with an unknown condition, but it still reads the limit.

**Program.**

1. Make three integers: `low` with 1, `high` with 5, and `threshold` with 3.
2. Make a list that holds one write reference, to `low`.
3. Call the function with the list, `high` and `threshold`.
4. Set `threshold` to 10. The list is still used in the next step.
5. Through the list, add 1 to every integer that it refers to.
6. After that, add `low` and `high`.

**A correct result.** In Rust, `low` is 2 and `high` is 6, so the sum is 8, and `threshold` is 10. In Matcha, `high` is 6 or 5, depending on the condition. When every condition is false, the sum is 7. The list holds references, not copies.

## How we check it

### Matcha

`scripts/check-matcha.sh taskN.mt` does both checks, as in round 1:

1. The checker must print `checker: accepted`.
2. The interpreter runs the program once for every combination of up to 10 `?` outcomes (1,024 runs). It must print `interpreter: no violation on any path`.
3. A reviewer reads the program and the printed final values of top-level integers, and checks the task's correct result. The final values are those of the path where every `?` is false.

### Rust

`scripts/check-rust.sh --round 2 taskN.rs N` does both checks, as in round 1. It compiles `writing-v2/rust-tests/taskN_test.rs`, which includes the writer's file with `include!(env!("WRITER_FILE"))`, first without and then with the tests.

1. `rustc` must accept the writer's file, and the script prints `rustc: accepted`. This step checks `main` too.
2. The tests must compile and pass, and the script prints `tests: passed`. If the tests do not compile, the names, the types or the lifetimes of the writer's items do not fit the task.
3. A reviewer reads the program and checks that it uses references where the task says so, without `unsafe`, `clone`, `Rc`, `RefCell`, or indexes instead of references in the items' fields and results.

The tests per task:

| Task | The tests check |
|---|---|
| 1 | A write through the result changes the first element above the limit, and the result points into the list. Without such an element, the list grows by the new element, and the result points at it. An empty list grows too. The list can grow after the last use of the results. |
| 2 | `token.start`, `token.end` and `slot.at` point at the right elements. The buffer can grow while the token is still used, and the input can grow while the slot is still used. |
| 3 | `call_twice` calls with 1, then 2. `add_twice` adds 3. `latest` calls the closure twice and gives back the reference from the second call. The counter can be written after the last use of the result of `latest`. |
| 4 | A value above the limit is appended after the old references, and the list points at it. A value equal to the limit is not stored. The limit can be written while the list is still used. |

### What the reviewer also records

1. **Task 1.** Whether the writer kept the first shape of the function, or changed it to get it accepted, for example to an index or to a second search. The rounds until accepted count either way.
2. **Task 3.** `addTwice` / `add_twice` must make a closure and pass it to `callTwice` / `call_twice`. A function that adds 3 directly passes the tests, but it does not do the task.
3. **All tasks.** The number of arrows in Matcha and of lifetime parameters in Rust, and every place where the writer split a value into parts only to satisfy the checker.
