# Findings

## Slice 1: locals, references, and blocks (2026-12-19)

Status: done. 1,000,000 generated programs found no hole after the fixes below.

### Holes and gaps that the fuzzer found

1. **Later reads in the same statement.** `writer.* = target;` reads `target` while `writer` is still about to be used for the write. The checker only counted reads in later statements. Fix: R6 counts reads in evaluation order within a statement. Rust rejects this too.
2. **A move did not count as a write.** Moving a `&` reference while a reader of it was in use crashed the checker. The draft already says "a move counts as a write", but RULES.md missed it. Fix: R8 includes moves.
3. **A write reference through a read reference.** `&reader.*.*`, where `reader` is a `*` reference to a `&` reference, gave write access through a read reference. R2 only checked the last reference on the path. Fix: R2 needs every reference on the path to be a `&` reference. Rust has the same rule.
4. **Reads through references created later.** In `first = *target; target = 2; second = *first; x = second.*.*;` the last line reads the value of `first`, through `second`, which did not exist when `target` was written. The checker only counted a name as read where the name appears in the text. Fix: the checker runs two passes. The first records every value that each step reads, including reads along paths. The second checks the rules against those reads.

Holes 1 and 4 are liveness problems. The draft's wording "a reference is in use until its last use" was right, but "use" must mean every real read of the value, not every place where the name appears.

### Where the checker is stricter than needed

In a sample of 50,000 programs, 632 were rejected although nothing broke at run time:

1. R3 and R4 (231 programs): a moved `&` reference that is used again. At run time, both names hold the same pointer, so nothing breaks. These rules are discipline, by design.
2. R8 and R9 (401 programs): a reference that is copied later but never followed again. The copy counts as a read of the value, but at run time nothing is read. Rust behaves the same way.

### Rules added during the slice

- R13: a write through `p.*` counts as a write to `p`. Without it, a reader of `p` could see the value behind `p` change.

## Slice 2: branches and loops (2026-12-19)

Status: done. 1,000,000 generated programs found no hole.

### What changed

1. The checker works on a graph of steps with edges for branches and loops. It merges the targets of each reference where paths meet, until nothing changes. A backward pass then computes which values are read later on some path, including later loop iterations.
2. The interpreter takes a list of choices for the `?` conditions, so fast-check picks the paths and shrinks them too.

### Checking the test itself

1. Coverage: in 50,000 programs, 54% contain a loop and 54% contain a branch.
2. A planted bug: when the checker stopped merging states where paths meet, the fuzzer found a hole after 49,138 programs and shrank it to 10 lines. So a run of 1,000,000 has a good chance to catch errors of this kind.

### Where the checker is stricter than needed

The interpreter tests only the path that the choices pick. Many programs that the checker rejects break only on a path that this run did not take, for example a loop body that ran zero times. So the count of "rejected, but nothing broke" overstates how strict the checker is. The rules R14 to R17 are as strict as Rust's for these cases.

### Holes found

None. The slice 1 rules, applied over a graph, already covered branches and loops. The new rules R14 to R17 only state what merging and loops mean for them.

## Slice 3: structures and fields (2026-12-20)

Status: done. 1,000,000 generated programs found no hole after the fix below.

### What changed

1. Loans sit on paths such as `line.from`. Two paths overlap if one starts with the other. A reference stored in a field is a holder at that path, such as `pair.start`.
2. The interpreter gives every field its own sub-cell. An access to a cell conflicts with every tag on a cell that it contains or that contains it.

### Hole found

1. **References inside a value under construction.** In `Lever { handle = &target, spare = target }`, the write reference to `target` belongs to no name while the next field reads `target`. The checker only looked at references held by names. The fuzzer found this in the first 2,000 programs. Fix: R19, these references are in use until the end of the statement. The same rule covers `lever = Lever { handle = &lever.spare, ... }`, where the assignment writes `lever` while the new value points into it. Rust rejects both.

### Checking the test itself

1. Coverage: in 20,000 programs, 36% build a structure literal, 14% borrow a field, and 6% assign a field.
2. A planted bug: when overlap compared paths only for equality, so that a lock on `line` did not cover `line.x`, the fuzzer found a hole after 443 programs.

### Result for the design

Field precision works as the draft describes: a reference into `line.from` leaves `line.to` free. The chain rule through fields (R7) needed no change. A reader of a structure keeps every reference inside it in use, and through them every place they point into.

The new hole is not about fields as such. It is about values that exist in the middle of an expression before any name holds them. Function calls in slice 4 have the same shape: arguments are values under construction until the call starts.
