# Rust task 1 log

- Rounds: 1
- Round 1: `rustc: accepted`, `tests: passed` (4 of 4). First version, no changes.
- Final version passes: yes. `rust-task1.rs` is the same as `rust-task1.round-1.rs`.

## What was hard

Nothing was hard. The only open question was the element type, because the task says "integers" and the tests are hidden. I took slices of `i32`, so a `&Vec<i32>` argument coerces too. The lifetime `'a` on both parameters and the result is the standard pattern, and the program reads the value into a copy before both `push` calls, so the borrow ends in time.

## Note on the process

The tool that reads files showed the whole `writing/tasks.md`, so the other tasks were visible too. Only task 1 was used.
