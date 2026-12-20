# Reading answers: Rust, reader 2

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | shop, park |
| 02 | no | 12 | road, origin |
| 03 | no | 12 | stops, origin |
| 04 | yes | - | samples |
| 05 | yes | - | ball.velocity, ball.position |
| 06 | no | 13 | ball.velocity, puck.velocity, puck.position |
| 07 | no | 18 | left, middle, right |
| 08 | yes | - | home, office |
| 09 | yes | - | pool |
| 10 | no | 21 | pool, shop |
| 11 | no | 17 | home, park |
| 12 | yes | - | sensor, minimum |

## Confidence

- 01: sure. `target` has its own anonymous lifetime, so `home` is free after the call.
- 02: sure. Answer 3 names all of `road`, because the signature borrows the whole `Line` for `'a`, not only `road.end`.
- 03: sure on 1 and 2. Answer 3 is unsure: the body only uses `points` for `first`, but the signature gives `first` the same `'a` as `fallback`, so Rust also ties `origin` to it.
- 04: sure. `range` is last used on line 18, so `samples.push` on line 19 is fine.
- 05: sure on 1 and 2. Answer 3 is unsure: `mover.step` itself points only at `ball.velocity`, but `Mover<'a>` has one lifetime for both fields, so Rust keeps the `ball.position` loan alive as long as `mover.step` is used.
- 06: sure on 1 and 2. Answer 3 is unsure for the same reason as 05: `puck.position` is in the list only because `Mover` has one lifetime.
- 07: sure. `&mut Selection<'a>` is invariant, so all three points join `'a`.
- 08: sure. `limit` has its own lifetime, so the write to `cafe` is fine. `newest` is a copy of the reference, so `visited` itself does not conflict.
- 09: unsure. I assume the elided `alloc` signature compiles, and that `path` dies after line 20, so the writes to `start` and `end` are fine.
- 10: sure. The first `attach` call is a separate `'a`, so `home` is not tied to `second`.
- 11: sure. Reassigning `marker` on line 16 is fine because `anchor` does not borrow `marker` itself, only `home` through it.
- 12: sure. `low` is last used on line 17, so the assignment to `sensor` on line 18 is fine.

## What was hard to read

The hardest part was question 3 when one lifetime parameter covers several fields or arguments (03, 05, 06): the code shows where the reference really points, but Rust's borrow checker merges all loans under one `'a`, so the "real" answer and the Rust answer differ. The arena programs (09, 10) needed careful reading of the elided `alloc` signature and the implicit reborrow of `&mut Point` as `&Point` in the `Segment` literal. Spotting where non-lexical lifetimes end the borrow (04, 09, 12) required tracking the last use of each reference by hand.
