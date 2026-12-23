# Reading answers: Matcha, reader b

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | ship.velocity |
| 02 | no | 29 | home |
| 03 | no | 26 | scores, limit |
| 04 | yes | - | first, second, note |
| 05 | yes | - | depot, market |
| 06 | no | 29 | targets, north, south |
| 07 | no | 25 | cursor.x |
| 08 | yes | - | bound, low, high |
| 09 | yes | - | depot.counts |
| 10 | yes | - | mill |
| 11 | no | 25 | config, fallback |
| 12 | yes | - | road, rail |

## Confidence

- 01: sure. `push` points into `ship.velocity` through `pilot`. `advance(pilot)` on line 26 moves `pilot` after the last use of `push`.
- 02: sure. `corner` is a copy of `homeLabel.anchor`, so it points at `home`. Line 29 writes `home.y` while `corner` is used on line 31.
- 03: sure. `record` reads `bonus` until its last call on line 30, so `bonus = round` on line 26 is an error. `boost` ends at line 19, so line 20 and line 21 are fine.
- 04: unsure. I assume that a write through `cursor.focus.*` is allowed although `cursor` is a `val`. `cursor.hint` may point at `first`, `second` or `note` after the loop.
- 05: sure. The `.*` arrow of `first` makes `start` point at `depot` or `market`, not into the list, so `append` on line 20 is fine.
- 06: sure. `chosen` points into `targets`, and through it at `north` or `south`. Line 29 writes `north.x` while `chosen` is used on line 30.
- 07: sure. `editor.guide` points at `ruler` and is used on line 26, so `ruler.y = 5` on line 25 is an error.
- 08: unsure. The closure `clamp` captures the name `bound`, which points at `low` or `high`. `shift` calls `clamp`, so the loan ends at line 26, and line 27 reassigns `bound` before `high.y` is written.
- 09: unsure. The arrow narrows `held` to `depot.counts`, so `keeper.*.total` on line 27 is a separate path.
- 10: sure. `anchor` is a copy of `second.spot`, so it points at `mill` only.
- 11: sure. `batch.rules` points at `config` or `fallback`, and the call `submit(&batch, count)` on line 30 reads what `batch` reaches.
- 12: sure. `focus` is reassigned on line 29 before its next use, so the write to `road.to.x` on line 28 is fine.

## What was hard to read

The hardest part was to decide how far a copied `*` reference keeps its source in use, for example `view.*.top.*.anchor` in 02 and `desk.*.pinned.*.spot` in 10. The primer does not say clearly whether writing through a `&` field of a `val` structure is allowed (04, 07, 10). Closures that call other closures (08) made it hard to find the real last use of a capture. Variables that are reassigned in loops (04, 12) needed careful tracking of every possible target.
