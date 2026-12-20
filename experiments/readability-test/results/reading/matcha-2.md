# Reading answers: matcha-2

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | shop, park |
| 02 | no | 12 | road.end, origin |
| 03 | no | 13 | stops |
| 04 | yes | - | samples |
| 05 | yes | - | ball.velocity |
| 06 | no | 11 | ball.velocity, puck.velocity |
| 07 | no | 15 | left, middle, right |
| 08 | yes | - | home, office |
| 09 | yes | - | pool |
| 10 | no | 11 | pool, home, shop |
| 11 | no | 18 | home, park |
| 12 | yes | - | sensor, minimum |

## Confidence

- 01: sure. The arrows exclude `target`, so the write to `home` on line 12 is fine.
- 02: sure.
- 03: sure. I read the two `last ->` entries as two arrows for one field.
- 04: sure. `append(archive, ...)` does not touch `samples`, and `range` is last used on line 19, before `append(samples, ...)` on line 20.
- 05: sure. Line 11 only reads `ball.velocity`, and `mover.target` covers only `ball.position`.
- 06: sure.
- 07: sure. After two calls, `chosen.target` may point at any of the three points.
- 08: unsure. I read `view[1]` as a copy of the stored `*Point`, so `newest` points where the list's references point. The arrows exclude `limit`, so the write to `cafe` on line 12 is fine.
- 09: unsure. I assume that `handle` stays usable on line 12 while `end` (a `&` cell of the same arena) is in use, as in the primer arena example. `middle` is a new cell, so it does not overlap `end`.
- 10: unsure. I assume a non-`unit` call may stand alone on line 9, because the MARK line comes before the first error. I included `home` because the arena may hold references to both `home` and `shop`, and the checker cannot tell which cell holds which.
- 11: unsure. I read the arrow `shape.*.Spot.*` as "where the `Spot` payload points", so `anchor` points at `home` or `park`, not into `marker`. Then line 17 is fine and line 18 is the first error.
- 12: sure. `low` is last used on line 22, so the assignment to `sensor` on line 23 is fine.

## What was hard to read

The arena programs (09, 10) were the hardest. The primer does not clearly say whether a stored `*Arena` borrow conflicts with a `&` cell made outside it, or whether a cell result also reaches the references that the arena stores. The arrow `shape.*.Spot.*` in 11 needed careful reading to decide whether it covers `marker` itself or only the target of its payload. The difference between `slice[i]` as an element copy and `*slice[i]` as a reference into the list was also easy to mix up.
