# Reading answers: Rust, reader A

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | ship (the call reborrows all of `*pilot`; `push` points at `ship.velocity`) |
| 02 | no | 32 | home, shop, home_label, shop_label (one lifetime `'a` in `Layer<'a>` merges all loans; `corner` points at `home`) |
| 03 | no | 27 | scores (through `view` and `best`), limit |
| 04 | yes | - | first, second, note, third (`third` because `hint` shares `'a` with `focus`) |
| 05 | yes | - | depot, market, harbor (all loans in `Route<'a>` flow into `start`; `start` points at `depot`) |
| 06 | no | 33 | targets, north, south |
| 07 | no | 29 | cursor (whole, through `editor.target`; `tip` points at `cursor.x`), ruler (shares `'a` in `Editor<'a>`) |
| 08 | yes | - | low, high |
| 09 | no | 30 | depot (whole, through `keeper`; `held` points into the list `depot.counts`) |
| 10 | yes | - | dock, mill (`'b` is invariant through `&mut Pin<'b>`; `anchor` points at `mill`) |
| 11 | no | 28 | config, fallback, jobs (`jobs` because `rules` shares `'a` with `queue`) |
| 12 | yes | - | road, rail (but `focus` is dead after line 31 until line 33 reassigns it, so the write at line 32 is fine) |

## Confidence

- 01: sure
- 02: sure on lines 1 and 2. Unsure on 3: `home` is the real target, but `shop`, `home_label` and `shop_label` also conflict because of the shared lifetime.
- 03: sure
- 04: sure on lines 1 and 2. Unsure on 3: `third` is only in the set because of the shared lifetime `'a`.
- 05: sure on lines 1 and 2. Unsure on 3: `harbor` is in the set only because the push at line 24 adds its loan to `'a`.
- 06: sure
- 07: sure on lines 1 and 2. Unsure on 3: `ruler` is in the set only because of the shared lifetime `'a`.
- 08: unsure. Line 30 is accepted only because `bound` is dead at line 29 (NLL liveness gap). The answer to 3 is sure.
- 09: sure
- 10: unsure. Acceptance depends on `first` and `second` loans not flowing into `'b`, and on `anchor` being dead after line 30.
- 11: sure on lines 1 and 2. Unsure on 3: `jobs` is in the set only because of the shared lifetime `'a`.
- 12: unsure. Acceptance depends on the liveness gap of `focus` at line 32. For 3, I list the points-to set. If the question means "conflicts at this exact point", the answer is `none`.

## What was hard to read

The hardest part was to separate where a reference really points from what the borrow checker thinks it points into. A struct with one lifetime for several fields (`Layer<'a>`, `Cursor<'a>`, `Editor<'a>`, `Batch<'a>`) merges all loans, so a sibling field's target also counts, and this is not visible at the use site. Programs 08, 10 and 12 needed careful liveness reasoning (reassignment gaps, last uses inside loops) to decide acceptance. Implicit reborrows at call sites and closure captures also hide which place is borrowed.
