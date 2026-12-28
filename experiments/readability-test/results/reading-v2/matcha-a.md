# Reading test v2: Matcha, reader A

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | ship.velocity |
| 02 | no | 29 | home |
| 03 | no | 26 | best, limit, scores |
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

- 01: sure. The arrow `-> body.*.velocity` limits `push` to `ship.velocity`. `advance(pilot)` on line 26 comes after the last use of `push`.
- 02: sure. `corner` is a copy of the stored `*home`, so it points at `home`. Line 29 writes `home.y` while `corner` is used on line 31.
- 03: sure. `record` captures `bonus` by read until its last call on line 30, so `bonus = round` on line 26 is the error. `boost` ends on line 19, before the `append` on line 20 and the write to `limit` on line 21.
- 04: sure. `guide` may point at `first`, `second` or `note` after the loop. The last use of `cursor` is line 22, so the writes on lines 23 and 24 are fine.
- 05: unsure. I read `-> values[_].*` as "where the elements point", so `start` points at `depot` or `market`, not into the list. Then the `append` on line 20 is fine.
- 06: sure. `chosen` points into `targets` and through it at `north` and `south`. The arrow excludes `weights`, so line 25 is fine. Line 29 writes `north` while `chosen` is used on line 30.
- 07: sure. `tip` ends on line 22. `editor.guide` points at `ruler` and is used on line 26, so `ruler.y = 5` on line 25 is the error.
- 08: unsure. `clamp` captures `bound`, which reaches `low` or `high`. `add` ends on line 20, `clamp` and `shift` end on line 26, and line 27 retargets `bound` to `origin`, so line 28 is fine.
- 09: unsure. I assume the arrow `-> stock.*.counts` lets line 27 write `keeper.*.total` while `held` (into `depot.counts`) is still in use. I also assume that `return &slots[0]` through a local slice is allowed.
- 10: unsure. I assume copying the stored reference `desk.*.pinned.*.spot` gives a reference to `mill` only, and it does not keep `desk`, `board` or `second` in use.
- 11: sure. `batch.rules` may point at `config` or `fallback`. `batch` is used again on line 30, so `fallback.step = ...` on line 25 is the error.
- 12: sure. The arrow `-> segment.*` excludes `window`, so `focus` never points into `frame`. Line 29 reassigns `focus` without a read, so the write to `road` on line 28 is fine.

## What was hard to read

The hardest part was to decide whether a reference copied out of a structure (programs 02, 10) still keeps the outer borrows in use, or only points at its target. The primer says this only for union payload arrows. Path precision through arrows (program 09, `keeper.*.total` next to a live `held` into `keeper.*.counts`) and the generic arrow `values[_].*` (program 05) needed careful reasoning, because Rust would reject similar code. Closures that capture other closures (`shift` capturing `clamp` in 08) made it hard to find the last use of each capture.
