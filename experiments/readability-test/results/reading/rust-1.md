# Reading answers: Rust, reader 1

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | shop, park |
| 02 | no | 12 | road, origin |
| 03 | no | 12 | stops, origin |
| 04 | yes | - | samples |
| 05 | yes | - | ball.velocity |
| 06 | no | 13 | ball.velocity, puck.velocity |
| 07 | no | 18 | left, middle, right |
| 08 | yes | - | home, office |
| 09 | yes | - | pool |
| 10 | no | 21 | pool, shop |
| 11 | no | 17 | home, park |
| 12 | yes | - | sensor, minimum |

## Confidence

- 01: sure. `target` has no `'a`, so `home` is not in the result.
- 02: sure on the error. For question 3, the result is `&line.end` or `fallback`, but Rust borrows all of `road`, not only `road.end`.
- 03: sure on the error. For question 3, the body only takes `&points[0]` for `first`, but the signature gives `first` the same `'a` as `fallback`, so the caller must assume `origin` too. If the key uses the body, the answer is `stops` only.
- 04: sure. `range` is last used on line 18, so the push on line 19 is fine.
- 05: unsure on question 3. `mover.step` points at `ball.velocity` only, but `Mover` has one `'a` for both fields, so Rust also blocks writes to `ball.position` while `mover.step` is used.
- 06: sure on the error. Same note as 05 for question 3: Rust also blocks `puck.position` through the shared `'a`.
- 07: sure.
- 08: sure. `cafe` is only borrowed for the call, and `newest` is a copy of the stored reference, so `visited` itself does not conflict.
- 09: unsure. I read `to: end` as a reborrow of `end` and `path` as dead after line 20, so lines 21 and 22 are fine.
- 10: sure. `second` points into `pool`, and `second.anchor` points into `shop`.
- 11: sure. Reassigning `marker` does not end the borrow of `home` that `anchor` carries.
- 12: sure. `low` is last used on line 17, so the write to `sensor` on line 18 is fine.

## What was hard to read

The hardest part was telling the place a reference really points at apart from what the lifetime says. Rust gives one lifetime to all fields of a struct (`Ends`, `Mover`) and to all inputs of a function, so the checker blocks more places than the code ever points at. I had to read the function signatures instead of the bodies and work out when each reference is last used (programs 04, 09, 12). The arena programs (09, 10) also need you to know that `alloc` ties the result to `&self` only and that `unsafe` hides the real aliasing.
