# Reading answers: Rust, reader B

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | `ship` (reached through `pilot`; `push` points at `ship.velocity`, but `steer` borrows all of `*pilot`, so the whole `ship` conflicts) |
| 02 | no | 32 | `home`; also `shop`, `home_label`, `shop_label`, because `Layer<'a>` uses one lifetime for the labels and their anchors |
| 03 | no | 27 | `best`, `scores`, `limit` |
| 04 | yes | - | `first`, `second`, `note`; also `third`, because `Cursor<'a>` uses one lifetime for `focus` and `hint` |
| 05 | yes | - | `depot`, `market`, `harbor` (all share the one lifetime of `Route<'a>`) |
| 06 | no | 33 | `targets`, `north`, `south` |
| 07 | no | 29 | `cursor` (reached through `editor.target`; `snap` borrows the whole point); also `ruler`, because `Editor<'a>` uses one lifetime for `target` and `guide` |
| 08 | yes | - | `bound`, `low`, `high` |
| 09 | no | 30 | `depot` (reached through `keeper`; `held` points into the list `depot.counts`, but `reserve` borrows the whole `Stock`) |
| 10 | yes | - | `mill`; also `dock`, because `&'a mut Pin<'b>` is invariant and ties the lifetime of `first.spot` to `'b` |
| 11 | no | 28 | `config`, `fallback`; also `jobs`, because `Batch<'a>` uses one lifetime for `queue` and `rules` |
| 12 | yes | - | `road`, `rail` |

Confidence:

- 01: sure
- 02: sure on 1 and 2, unsure on 3 (whether the extra places from the shared lifetime count)
- 03: sure on 1 and 2, unsure on 3 (whether the closure capture of `best` counts as a place)
- 04: sure on 1, unsure on 3 (`third` through the shared lifetime)
- 05: unsure (I rely on `Vec` drop not keeping the borrow of `market` alive at line 32)
- 06: sure
- 07: sure on 1 and 2, unsure on 3 (`ruler` through the shared lifetime)
- 08: unsure (I rely on the gap in liveness of `bound` at line 29 that ends the borrow of `high`)
- 09: sure
- 10: unsure (accepted by my reading; `dock` in 3 comes from invariance only)
- 11: sure on 1 and 2, unsure on 3 (`jobs`)
- 12: unsure (I rely on `focus` being dead at line 32 between its last use and its reassignment)

What was hard to read: The hardest part was to see which places one shared struct lifetime ties together, for example `Cursor<'a>`, `Batch<'a>` and the invariant `Pin<'b>` behind `&mut`, because the source shows no hint of it. Reassigned references (`focus`, `bound`, `guide`) needed a mental liveness walk to decide if an old borrow still holds at a later write. Closure captures were also hard, because the capture mode and the captured place (`best` or `*best`) are invisible in the code. Reborrows through `&mut` fields of non-`mut` bindings (`editor.target`, `board.active`) needed a second look to confirm that they compile.
