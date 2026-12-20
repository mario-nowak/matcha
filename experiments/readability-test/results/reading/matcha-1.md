# Reading answers: matcha-1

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

- 01: sure
- 02: sure
- 03: sure (unsure whether two arrows for the same field `last` are valid syntax, I assumed yes)
- 04: sure
- 05: sure
- 06: sure
- 07: sure
- 08: unsure (I assumed `view[1]` copies the `*Point` element, so `newest` does not point into `visited`)
- 09: unsure (I assumed `createMutable(pool, ...)` while `handle` borrows `pool` is fine, because `create` does not overlap the whole arena)
- 10: unsure (line 9 discards a non-`unit` result, and the primer only says a `unit` call can stand alone. I assumed this is allowed. For question 3, I assumed the checker tracks the stored references per arena, so `home` is included)
- 11: unsure (I assumed the arrow `shape.*.Spot.*` points at the target of the Spot reference, so the assignment to `marker` on line 17 is fine)
- 12: sure

## What was hard to read

The arrow `shape.*.Spot.*` in program 11 was the hardest: it was not clear whether the result also borrows `marker` itself or only the place behind its Spot reference. In program 10, the primer does not say whether stored references behind an arena are tracked per cell or for the whole arena, so `home` may or may not count. In program 08, it was unclear whether indexing a slice of references gives a copy of the reference or a reference into the list. The rule "a call that returns `unit` can stand alone" made me doubt whether a discarded non-`unit` result is an error.
