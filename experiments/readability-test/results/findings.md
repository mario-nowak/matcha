# Findings of the readability test

## Matcha accepts "get or insert", Rust does not (2026-12-20)

The task: a function takes a write reference to a list and returns a write reference to the first element that meets a condition. If there is none, it appends a new element and returns a reference to that one.

**Matcha accepts the natural code.** It returns early from inside the loop, then appends and returns a reference to the new element. The checker accepts it, and the interpreter finds no error on any path. Reference solution: `writing-v2/solutions/task1.mt`.

**`rustc` 1.96 rejects the natural code.** All three natural forms fail with E0499: a `for` loop over `iter_mut()` with an early return, `if let … find`, and `match … find`.

```
error[E0499]: cannot borrow `*values` as mutable more than once at a time
 --> natural.rs:7:5
1 | pub fn find_or_append(values: &mut Vec<i32>, limit: i32, fresh: i32) -> &mut i32 {
  |                               - let's call the lifetime of this reference `'1`
2 |     for value in values.iter_mut() {
  |                  ------ first mutable borrow occurs here
4 |             return value;
  |                    ----- returning this value requires that `*values` is borrowed for `'1`
7 |     values.push(fresh);
  |     ^^^^^^ second mutable borrow occurs here
```

This is a known limit of Rust's current borrow checker: "problem case #3" in the NLL RFC. Polonius is meant to fix it, but it is not stable yet. The usual workaround searches for an index with a read borrow and takes the write reference afterwards (`writing-v2/solutions/task1.rs`).

**Why Matcha accepts it.** A reference is in use only on the paths where it is read later. The early `return` leaves the loop, so on the path that appends, no reference into the list is in use.

## Matcha captures whole names, Rust captures places (2026-12-20)

**What fails in Matcha.** A Matcha closure captures whole names. Two cases fail where Rust is fine:
1. A closure that writes through a captured write reference (`counter.* = …` with `counter: &int`) writes the name `counter`. So it needs a `var` or a move with `[^counter]`.
2. Two closures over different fields of one structure conflict.

Rust captures the places a closure uses ("disjoint captures", since the 2021 edition), so both work there.

**A fix.** Capture places instead of names, as Rust does. The checker already tracks places, so only the capture step changes. The interpreter would change too, because a closure would then hold references to places.

## Fields are separate in Matcha, but not in Rust (2026-12-20)

In writing task 2 of round 2, a structure holds references into two different values. Rust needs two lifetimes. It also needs the structure split into separate variables, because Rust tracks a borrow per variable, not per field. Matcha tracks each field and accepts `lexed.token…` directly.

## Writing round 2: what the writers had to change (2026-12-20)

One fresh agent per language wrote the four tasks of `writing-v2/tasks.md`. The Matcha writer had only the primer. Both had at most 10 rounds per task. The logs are in `results/writing-v2/`.

| Task | Matcha | Rust |
|---|---|---|
| 1. Get or insert | **Natural shape, accepted in round 1.** Return early from inside the loop, otherwise append and return the new element. | **Changed shape before the first try.** The writer knew the natural code fails with E0499, so it searched for an index first and took the write reference afterwards. |
| 2. Tokens from two sources | **One arrow per field, accepted.** `Lexed { token -> inputView[_], slot -> bufferView[_] }`. The structure is used as it is. | **Two lifetimes were not enough.** Round 1 failed with E0502 twice. The writer had to split the structure into separate variables, `let Lexed { token, slot } = …`, only to satisfy the borrow checker. |
| 3. Callbacks | Accepted. The closure needs `[^total]`, which the primer states. | Accepted in round 1. |
| 4. Store into a parameter | Accepted in round 1. | Accepted in round 1. |
| Rounds in total | 6. The two extra rounds came from the prototype's rule that every name in a program is unique, not from references. | 5 |

**What this shows.** On the two tasks where Rust's borrow checker is known to be awkward, the Matcha writer wrote the natural code and it was accepted. The Rust writer had to change the shape of its code twice, both times only for the borrow checker:
1. An index instead of a reference.
2. A structure split into separate variables.

**Limits.**
- This is one writer per language.
- The Matcha writer counted the elements in task 1, because the small language has no list length.
- The Rust writer knew about E0499 from its training, so the cost of task 1 in Rust showed up as a changed shape, not as extra rounds.

## Reading round 2: arrows promise more precision than the checker gives (2026-12-20)

Rust readers scored better in round 2: 33.3 of 36 on average, against 30.3 for Matcha. See `results/reading-v2/scores.md`.

Almost every Matcha miss had one cause:
1. A function's arrow names one field, such as `-> stock.*.counts`.
2. The caller passes a reborrow of the whole value, `reserve(&keeper.*, 3)`.
3. The readers trusted the arrow. The checker keeps the whole reborrow locked while the result is in use.

So the notation reads the way it is meant, but the checker is coarser than the notation. A possible fix: after a call, a reborrowed argument stays locked only where the result's arrows point. It needs a prototype slice to show that it is sound.

