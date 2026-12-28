# Rust writer log, round 2

Lifetime parameters in the final files: task 1: 0 (elided), task 2: 2 on `lex` and on `Lexed` (1 on `Token`, 1 on `Slot`), task 3: 1 (`latest`), task 4: 1 (`keep_if_above`).

## Task 1: find or append

- Rounds: 1
- Round 1: `rustc: accepted`, `tests: passed` (6 tests). First version.
- Final version passes: yes.
- What was hard: I knew in advance that the natural shape (return the reference from inside a `for` loop over `iter_mut()`, then `push`) is rejected by the current borrow checker with E0499. So I did not write it. I wrote a first search with `position` and then took `&mut list[index]`. The result is still a reference, but the function uses an index inside to get it. The reviewer should count this as a changed shape that I chose before the first round, not after a rejection.

## Task 2: tokens that borrow from their input

- Rounds: 2
- Round 1: `rustc: rejected`, two E0502 errors: `buffer.push(20)` while `first.token` is still used, and `input.push(4)` while `second.slot` is still used. The signature already had two separate lifetimes.
- Round 2: `rustc: accepted`, `tests: passed` (3 tests). I changed `let first = lex(...)` to `let Lexed { token: first_token, slot: first_slot } = lex(...)`, and the same for the second call.
- Final version passes: yes.
- What was hard: The two lifetimes in the signature are not enough. A use of `first.token` keeps the whole local `first` live, and with it the buffer lifetime. I had to split the `Lexed` value into its parts only to satisfy the checker.

## Task 3: callbacks

- Rounds: 1
- Round 1: `rustc: accepted`, `tests: passed` (4 tests). First version.
- Final version passes: yes.
- What was hard: Nothing failed. The only choice was the bound on `latest`: `F: Fn() -> &'a i32` with a lifetime parameter on the function, so that the result outlives the borrow of the closure. `add_twice` makes a closure and passes it to `call_twice`.

## Task 4: a function that stores a reference into a parameter

- Rounds: 1
- Round 1: `rustc: accepted`, `tests: passed` (3 tests). First version.
- Final version passes: yes.
- What was hard: Nothing failed. The signature needs one shared lifetime `'a` for the list elements and the value, and none for the limit. The loop needs a double dereference `**element += 1`.

## Rule note

In task 2, round 2, my shell command started with an empty `python3` heredoc by mistake. It ran no code and read no file. I did not run any other command than the check script and the file writes.
