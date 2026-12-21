# Explicit or automatic frees: three programs side by side

Date: 2026-12-20. This compares the two options of open point 20.1 (now in `open-points.draft.mt`) on three programs. Each program exists in both versions, and a diff of the two shows only the frees. The explicit-frees versions are here. The automatic-frees versions moved to mario-brain (`01-projects/02-software/01-matcha/value-semantics-history/`) on 2026-12-21.

| Program | Explicit | Automatic | Difference |
|---|---|---|---|
| `log-export` (request handler, files, small arena) | 74 | 72 | 2 lines (3%) |
| `order-total` (JSON tree in a request arena) | 140 | 135 | 5 lines (4%) |
| `lru-cache` (long-lived cache, eviction list) | 169 | 154 | 15 lines removed, 4 changed (9%) |
| All three | 383 | 361 | 22 lines (6%) |

The counts are code lines: no blank lines, no comment-only lines.

## What the difference is made of

1. **`defer free(^x);` after a declaration.** There are 7 of these in the three programs. They are the cheapest kind: one line, always in the same place, as in Zig.
2. **A `destroy` method for a type that only holds memory** (11 lines in the cache). With automatic frees, the compiler generates it. This cost is not built into explicit frees: if `free(x)` frees memory recursively, as it does in the prototype, `destroy` goes away in the explicit version too. Then the cache is 158 against 154 lines, and all three programs are 372 against 361 (3%).
3. **`errdefer free(^x);` in a function that allocates several things** (3 lines in `put`). This is the kind of line that 20.1 was decided against on 2026-12-16. Each `try` is an exit, and each exit must account for each owner.
4. **`free(^replace(&place, ^new))` instead of `place = new`** (3 lines in the cache). The line count is the same, but the line is harder to read.

## What stays in both versions

1. **Resources:** `defer connection.close()`, the drain loops that close files, and `reserve` with `appendWithinCapacity`. Most of the bookkeeping in `log-export` is this, and it does not change.
2. **Allocation:** each allocator argument and each `try`.
3. **The order "each step that can fail comes first"** in the cache's `put`. The cache needs it to stay consistent, not to free memory.

## What the prototype says about safety

Both options are sound. Slices 9 and 10 found no hole in a million programs with explicit frees, and slices 1 to 8 found none with automatic frees. So explicit frees buy no extra safety. They only make visible where memory dies.

## Open points that the ports found

1. **The order of automatic frees.** In `order-total`, the arena's nodes point into `body`. If `body` is freed first, the arena briefly holds dangling references. That is safe only if freeing an arena never reads its values. Rust frees in reverse order of declaration. Matcha needs a rule too.
2. **Dropping an owner result without a marker.** In the cache, `positions.remove(key)` returns the old key, and the automatic version simply drops it. A visible discard form could be worth it.
3. **Early exits are untested.** The prototype has no `return` in the middle of a body and no `try`. The `errdefer` cost and its soundness are measured only on paper so far.

## Reading of the numbers

- **With an arena, explicit frees are cheap,** at 3 to 4% of the lines, and that is how request code is usually written.
- **Without one, they cost more,** at 9% in a long-lived structure. With recursive `free`, most of that goes away.
- **What stays costly is the error path,** `errdefer` in functions that allocate more than once. That is the same reason as on 2026-12-16.
