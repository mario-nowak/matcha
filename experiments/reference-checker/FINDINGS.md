# Findings

## Summary (2026-12-20)

All eight slices are done. Each one ended with 1,000,000 generated programs, checked by the static checker and run by an independent interpreter, without a hole. Each one also caught a bug planted on purpose, which shows the test can find errors of that kind.

### Holes the fuzzer found, now fixed

| Slice | Hole | Rule |
|---|---|---|
| 1 | A read later in the same statement was not counted as a use. | R6 |
| 1 | A move did not count as a write. | R8 |
| 1 | A write reference could be taken through a read reference. | R2 |
| 1 | A value read through references created later was not counted as used. | R6 |
| 3 | References inside a value under construction belonged to no name. | R19 |
| 4 | The draft's case 7 (a field arrow replaces the old target) is unsound. | R22 |
| 4 | A call reads everything its arguments reach. | R23 |
| 4 | An arrow means "into", not "exactly". | R24 |
| 7 | A closure body could move a captured value out. | R33 |
| 7 | A moved closure could still be called. | R4 |

### Changes to the design

1. **Parameter arrows add targets, they never replace them.** This reverses the draft's case 7, which the user confirmed on 2026-12-18. A signature cannot promise that the body stores on every path.
2. **"In use" means every real read of a value.** That includes reads later in the same statement, reads through references created later, and reads inside a called function. The draft's "until its last use" was right, but "use" needed this meaning.
3. **A call uses everything its arguments reach (R23).** A signature says where references may point after a call, but not what the body reads.
4. **Closures leave out two features.** Arrows in function types and closures that can be called once are left out. The prototype uses a stricter rule instead (R33).

### What held up without change

1. Paths as places, with field precision (slice 3).
2. `[_]` for every element of a list (slice 6).
3. Boxes as an inline part of their owner (slice 5).
4. Function signatures with arrows, checked once against the body and used alone at the call (slice 4).
5. One generic signature for every type argument, with `.*` on `T` meaning "wherever its references point" (slice 8).

### Weak spots of the test

1. The interpreter runs one path per program, so "rejected, but nothing broke" overstates how strict the checker is.
2. Coverage of the newer slices is thin. About 1% to 2% of generated programs are accepted and use closures or generic calls. The planted generic bug needed 87,710 programs.
3. The draft's case 7 problem was found by a hand-written program, not by the fuzzer. Function bodies that store on some paths only were too rare.
4. The language is a small model of Matcha: no real conditions, no `match`, no errors with `try`, no tasks, no resources.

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

## Slice 4: functions with arrows (2026-12-20)

Status: done. 1,000,000 generated programs found no hole after the fixes below, and 100,000 more after the last fix.

### What changed

1. Inside a function, what a parameter points at is an unknown place named after the path, such as `point.*` or `pair.*.start.*`. At `return`, the checker compares the result's targets with the result arrows (R21). At the end, it compares every reference behind a write reference parameter with the parameter's arrows (R22).
2. At a call, the checker uses the signature only. It resolves each arrow against the argument values in the caller.

### Holes and design problems found

1. **The draft's case 7 is unsound.** The draft says that after `select(&selection, *right)`, the old target of `selection.target` is free again, because the arrow replaces what the field points at. But the arrow only says where the field *may* point after the call. A body like `if ? { selection.*.target = point; }` stores on one path only, and then the field still points at the old target. A hand-written program showed this at once: the checker accepted it, and the interpreter reported a write to the old target while the field still pointed there. The fuzzer missed it, because accepted programs with field arrows and a store on only some paths were too rare. Fix: arrows add targets, they never replace them (R22). Replacing would need a signature that promises "the body stores on every path", which the arrow syntax cannot express. The user confirmed case 7 on 2026-12-18. This finding reverses it.
2. **Calls read through their arguments.** `f(*pair)`, where `f` reads `pair.*.start.*.x`, reads the value of `pair.start`. The caller only borrowed `pair`, so it did not count `pair.start` as used, and a write to its target in between went unnoticed. The fuzzer found this in the first 80,000 programs. Fix: R23, a call uses every value its arguments reach. This is the function version of hole 4 of slice 1.
3. **Arrows mean "into", not "exactly".** `-> line.*` lets the result point anywhere inside `line`. The checker first stored `line` as the exact target, then followed it with the wrong type and crashed. Fix: R24, a target narrows to the places of the right type when it is followed. Locks still cover the whole place, which is coarse but sound.

### Checking the test itself

1. A planted bug: when the return check R21 was off, the fuzzer found a function that returns `&` to its own local after 1,799 programs.
2. Coverage is the weak spot of this slice. In 20,000 programs, about 5% call a function from accepted main code. Field arrows with a store on some paths only are rare, which is why the fuzzer missed problem 1. A later round should generate more targeted function bodies.

### Result for the design

The core idea holds: a function body is checked once against its signature, and a call uses the signature only. Two parts of the draft had to change: parameter arrows add instead of replace, and a call counts as a use of everything its arguments reach. Both make the checker stricter, never looser.

## Slice 5: heap values with `Box` (2026-12-20)

Status: done. 1,000,000 generated programs found no hole.

### What changed

1. The checker treats the value of box `b` as the inline path `b.box`. Frees, liveness, moves and overlap then work as for fields, with no new mechanism.
2. The interpreter has a run-time ownership model: a box is a pointer to a heap cell. A move marks the source as moved out, a drop frees the heap cell recursively, and it reports `use-after-move` and `double-free`.

### Checking the test itself

1. Coverage: in 20,000 programs, 2,724 are accepted and use a box. 625 of them borrow into a box, and 1,239 move one.
2. A planted bug: when the use-after-move check R4 was off, the fuzzer found `f0(^v2); f0(^v2);` after 61 programs.

### Where the checker is stricter than needed

Moving a box while a reference into its value is in use is safe at run time, because the value stays at its heap address. The checker rejects it anyway (R8), because the new owner could drop the box while the reference is still in use. The draft chose this on purpose, as Rust does.

### Holes found

None. Box needed no new rule beyond "the value in a box is an inline part of the box". The slice 1 to 4 rules covered the rest.

## Slice 6: lists, slices and loops over them (2026-12-20)

Status: done. 1,000,000 generated programs found no hole.

### What changed

1. The checker treats every element of list `l` as the inline place `l._` (R28). Indexes, slices, element references and loops work through the existing path machinery.
2. The interpreter gives a list a buffer cell with one sub-cell per element. Every `append` reallocates the buffer, so a reference into an old element really dangles.

### Checking the test itself

1. Coverage: in 20,000 programs, 1,888 are accepted and use a list. Among them, 168 append, 165 loop and 123 index.
2. A planted bug: when `append` counted as a read instead of a write, the fuzzer found a hole after 2,143 programs. It shrank to four lines: a reference to the list, an `append`, then a read through the reference.

### Where the checker is stricter than needed

A reference to `points[1]` blocks a write to `points[0]`, because both are `points._`. That is the `[_]` rule from the draft, as strict as Rust. Library functions with unsafe code inside, such as `swap` or a split, can cover the cases that need two elements at once.

### Holes found

None. The `[_]` rule from the draft works as written. The function `first(values: []Point): *Point -> values[_]` from the generics discussion checks and calls as expected.

## Slice 7: closures (2026-12-20)

Status: done. 1,000,000 generated programs found no hole after the fix below.

### What changed

1. Creating a closure borrows each capture, or moves it in. The closure value holds the loans at the path `closure.name`, like a structure holds references in its fields.
2. A closure body is checked like a function body, with its captures as unknown outside places.
3. The interpreter resolves a captured name in the body to the captured cell, through the capture's tag. Every access in the body is then checked against the rest of the program.

### Hole found

1. **A closure body moved a captured value out.** `(n: int) => { var stolen = boxed; }` only borrows `boxed`, but the body moved the box out of it. Inside the body check, a capture looked like a by-value parameter, which may be moved. The fuzzer found this in the first 20,000 programs. Fix: a closure body cannot move a captured value out (R33). Rust handles this with closures that can be called only once (`FnOnce`), which the draft discussed as `^() => unit`. The prototype leaves those out.

### Checking the test itself

1. Coverage: in 20,000 programs, 1,188 are accepted and create a closure, and 186 of them call one.
2. A planted bug: when creating a closure took no loans on its captures, the fuzzer found a hole after 950 programs.

### Result for the design

The draft's closure model holds: inferred captures, `*` and `&` parameters for read and write calls, and results that point into the closure. Two parts were left out on purpose, and the prototype uses a stricter rule for each: arrows in function types, and closures that can be called once.

The model also confirms the earlier idea that closures are sugar. Every closure rule here is a structure rule (captures are fields holding references) plus a function rule (the body is checked against its captures like parameters).

## Slice 8: generic functions (2026-12-20)

Status: done. 1,000,000 generated programs found no hole in generics. The same run found one more hole in closures, which is fixed.

### What changed

1. The type pass infers `T` at each call and checks `Copyable` (R35). It stores the inferred types on the call.
2. Inside a generic body, a value of `T` counts as a possible reference to an unknown place `value.*`. At a call, the checker resolves the arrows with the inferred type (R36).
3. The interpreter needed no change. It works on run-time values only, so a value of `T` runs as whatever it holds.

### Hole found, in closures

1. **A moved closure could still be called.** `var moved = keepValues; keepValues(0);` called an owning closure after it moved. The closure call did not check R4. Fix: one line in the closure call.

### Checking the test itself

1. Coverage: in 20,000 programs, 370 are accepted and call a generic function. The six working templates are all called. `g4`, which needs a list behind a write reference and an owned argument, is the rarest.
2. A planted bug: when `.*` on a declared `T` resolved to nothing at a call, the fuzzer found a hole after 87,710 programs. That is the slowest find of all slices, because generic calls with reference types are rare.

### Result for the design

The central claim from the generics discussion holds: one signature such as `first<T: Copyable>(items: []T): T -> items[_].*` is sound for `int`, `Point`, `*Point`, a structure with references, and a box with a reference. The only subtle point was the meaning of `.*`. It has to come from the declared signature (on `T`: wherever its references point), not from the type at the call, or a box would be entered instead of followed.

