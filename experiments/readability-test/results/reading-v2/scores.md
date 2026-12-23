# Round 2 reading scores (2026-12-20)

Strict scoring. Question 3 counts as correct only if the set of places matches the key exactly. A field instead of the whole variable, or an extra place, counts as wrong.

| Reader | 1. Accepted? | 2. First error line | 3. Places | Total |
|---|---|---|---|---|
| Matcha A | 11 | 11 | 8 | 30 / 36 |
| Matcha B | 11 | 11 | 9 | 31 / 36 |
| Matcha, smaller model | 11 | 11 | 8 | 30 / 36 |
| Rust A | 12 | 12 | 12 | 36 / 36 |
| Rust B | 12 | 12 | 10 | 34 / 36 |
| Rust, smaller model | 11 | 11 | 8 | 30 / 36 |

The averages are 30.3 for Matcha and 33.3 for Rust. Rust readers did better in round 2.

## Why the Matcha readers lost points

Almost all Matcha misses have one cause. Every Matcha reader made them, in pairs 01, 07 and 09.

1. A function's arrow names one field, for example `reserve(stock: &Stock, amount: int): &int -> stock.*.counts`.
2. The caller passes a reborrow of the whole value: `val held = reserve(&keeper.*, 3);`.
3. The readers trusted the arrow. They took `held` to keep only `depot.counts` locked, so a later `keeper.*.total = tally;` looked fine.
4. The checker keeps the whole reborrow `&keeper.*` locked while `held` is in use, so it rejects that line. Pair 09 is an error for this reason, and all three Matcha readers took it as accepted.

Rust readers know that a reborrow of `&mut` locks the whole value, so this trap did not catch them.

## What this means for the design

In these cases, the readers read the arrow the way it is written, and the checker is coarser than the arrow. That points to a change in the checker, not in the notation: after a call, a reborrowed argument could stay locked only where the result's arrows point. In pair 09 that is `depot.counts`, not all of `depot`. The prototype would have to show that this is sound before it goes into the rules.

## Other misses

- Matcha A and Rust B listed the reference variable `best` in pair 03 next to the places it points into.
- The smaller Matcha model answered `none` in pair 12 (the key is `road`, `rail`).
- The smaller Rust model took pair 08 as an error, missed two places in pair 02, added one in pair 10, and also answered `none` in pair 12.
- Rust's shared lifetimes (one `'a` for a whole structure) cost the smaller Rust model points, but not the two larger Rust readers. Both larger readers knew the rule and listed the extra places on purpose.

## Scores after slices 14 and 15 (2026-12-20)

The readers' answers stay the same. Only the Matcha key changes, as `answers.md` explains.

| Reader | Before | After | Change |
|---|---|---|---|
| Matcha A | 30 | 31 | +2 for pair 09 (questions 1 and 2), −1 for pair 08 (question 3) |
| Matcha B | 31 | 32 | the same |
| Matcha, smaller model | 30 | 31 | the same |
| Rust A, B, smaller model | 36, 34, 30 | unchanged | – |

The averages are now 31.3 for Matcha and 33.3 for Rust.

**What slice 14 fixed.** All three Matcha readers took pair 09 as accepted. The checker now agrees with them.

**What it did not fix.** In pairs 01, 07 and 09, the readers still named only the field the arrow names, for example `ship.velocity`. But the original write reference (`pilot = &ship`, `keeper = &depot`) is still used later, and it locks the whole value. That is true in Rust too, and the Rust readers saw it. This miss is not about arrows. It is about an outer write reference that stays in use.

**What slice 15 changed against the readers.** In pair 08, the readers had named `bound`, which was right under the old capture rule. Under the new rule the closure no longer locks `bound`.

