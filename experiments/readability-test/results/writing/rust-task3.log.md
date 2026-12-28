# Rust task 3 log

Rounds: 1

## Rounds

1. `rustc: accepted`, `tests: passed` (2 of 2). First version, no changes.

## Final result

The final version `rust-task3.rs` passes. It is identical to `rust-task3.round-1.rs`.

## What was hard

The main decision was the lifetimes: `Node<'a>` and `Tree<'a>` hold `&'a` references, and `build_tree` takes `&'a Arena` and gives back `&'a mut Tree<'a>`, so both trees can be live while the first one is written. The task text did not say whether `Arena` is generic or whether `alloc` takes `&self`, so I assumed a non-generic arena with `alloc(&self, value)`, which the two-live-trees requirement implies. The `Copy` requirement forced `#[derive(Clone, Copy)]` on both structures. I also had to guess the integer type (`i32`), which the task does not name.

## Process note

Before reading task 3, I ran one `grep` for the headings of `writing/tasks.md` to find the task's line range. I then read the sections "For every task", "Task 3" and "How we check it" of that file. I did not open `rust-tests/arena.rs` or any other file.
