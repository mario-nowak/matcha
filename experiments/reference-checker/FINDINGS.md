# Findings

## Summary (2026-12-20)

All sixteen slices are done. Slices 9 to 16 were added on 2026-12-20: explicit frees and files, arenas, early exits and errors, unions, recursion, precise call results, closures that capture places, and recursive structures. Each slice ended with 1,000,000 generated programs, checked by the static checker and run by an independent interpreter, without a hole. Each one also caught a bug planted on purpose, which shows the test can find errors of that kind.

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
| 6 | A store into one list element dropped the references of the others. Found by hand while writing slice 9. | weak update |
| 9 | A closure body could overwrite a box it owns without freeing it. | R38 |
| 7, 9 | A function could copy a closure out of a reference, even when the closure owns moved values. | written function types own |
| 7, 9 | An owning or writing closure could be assigned to a name whose closure type does neither. | closure types must fit |
| 11 | An `errdefer` could free a value that was already passed on with `^` to the failing call. Found by hand in a sample program. | R4, R48 |

### Changes to the design

1. **Parameter arrows add targets, they never replace them.** This reverses the draft's case 7, which the user confirmed on 2026-12-18. A signature cannot promise that the body stores on every path.
2. **"In use" means every real read of a value.** That includes reads later in the same statement, reads through references created later, and reads inside a called function. The draft's "until its last use" was right, but "use" needed this meaning.
3. **A call uses everything its arguments reach (R23).** A signature says where references may point after a call, but not what the body reads.
4. **Closures leave out two features.** Arrows in function types and closures that can be called once are left out. The prototype uses a stricter rule instead (R33).
5. **A closure type must say what the closure may own and write.** A written function type such as `(int) => unit` stands for any closure. So a closure behind a reference can be called, but not copied out. A value can only go where its closure type fits.
6. **Explicit frees and arenas are sound in this model (slices 9 and 10).** Every owner must be consumed on every path. Values from an arena are borrows. `-> new a.*` gives each call its own place.
7. **Early exits, errors and unions are sound too (slices 11 and 12).** Each `return`, `fail` and failing `try` leaves every block, runs its `defer` (and `errdefer` on errors), and ends its names. A `match` binding keeps the union in use.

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

## Slices 9 and 10: explicit frees, files and arenas (2026-12-20)

Status: done. 1,000,000 programs without arenas, then 1,000,000 programs with arenas, found no hole.

### How the work was split

1. I wrote the syntax, the AST, the parser, the printer and two specs: what the features do at run time, and the rules R37 to R44.
2. Three subagents worked in parallel:
   - one on the type pass, the checker, the rules and the tests
   - one on the interpreter, from the run-time spec only, without seeing the rules or the checker
   - one on the generator
3. I fuzzed, fixed the holes and planted the bugs.

### Holes, now fixed

1. **A store into one list element dropped the references of the others.** The checker subagent found this by hand. After `s[0] = *y`, the checker forgot where `s[1]` pointed. This hole was older than slice 9 (slice 6). Fix: a store into a place that stands for several values merges with what is there.
2. **A closure body could overwrite a box it owns.** `[^boxed] () => { boxed = Box(2); }` dropped the old box. Found after a few thousand programs. Fix: R38 treats a capture like a place behind a reference. The body cannot know whether the capture still owns its value.
3. **A function could copy an owning closure out of a reference parameter.** `item f(action: &(int) => unit) = { var copy = action.*; };` made two owners of the same captured box. Found after 223,759 programs. This hole is older than slice 9 (slice 7), but only leaks showed it. Fix: a written function type stands for any closure, so it counts as owning, and nothing can copy it out of a reference.
4. **A closure type could hide what a closure owns or writes.** After `var plain = () => 1;`, the assignment `plain = owning;` hid the box that `owning` holds. Found after 435,507 programs. The same gap existed for closures that write. Fix: a value goes into a place only if the place's closure type allows at least what the value's closure does.
5. **The checker crashed on a replaced arena.** `replace(&arena, Arena())` while values from it were in use is rejected correctly. But the first passes run past rejected statements and lost a reference there. Fix: the first passes skip a lost reference, and only the check pass treats it as an error.

### Checking the test itself

| Planted bug | Found after |
|---|---|
| `free` only reads its value instead of writing it | 6,758 programs |
| Values from an arena hold no loan, so freeing the arena ignores them | 922 programs |
| The `new` check is off, so a function can return a parameter under `new` | 88,258 programs |
| The `new` check also allows the whole arena | not found in 1,000,000 |

The last one is not a weakness of the test. In a callee, an old value in the arena can never show up under the arena's own name, so the planted case cannot happen. I kept it in the table to be honest about the attempt.

### Coverage

- In 20,000 programs: 10,004 use explicit frees, 4,521 open files, 3,085 drain a list, and 5,276 use an arena.
- 7,145 of the 20,000 are accepted. Of those, 1,311 use an arena, and 218 call a function with a `new` arrow.

### Results for the design

1. **Explicit frees with files are sound.** "Consume every owner on every path" works with `defer`, drain loops, `replace`, closures and generics. The holes it found were about closure types, which hide ownership. They were not about the rule itself.
2. **Arenas work as borrows.** Two write references from one arena at the same time are accepted. Freeing the arena while a value is in use is rejected.
3. **`-> new a.*` is sound in this model.** Each call gets its own place, and the callee can only return places it created. This is the idea from the request handler discussion, and it held.
4. **One site in a loop is one place.** Values made by the same `create` in different iterations conflict. That is stricter than needed, but sound.

### Left out and weak spots

1. **No early exits.** There is no `return` in the middle of a body and no `try`, so `errdefer` is untested. `defer` only runs at the end of a block.
2. **No arrows on `*Arena` parameters.** A function that gets `*Arena` cannot store a reference to a place outside the arena into it, because R22 allows arrows only on write references.
3. **A plain arrow `-> a.*` stands for the whole arena.** Two results of such a function conflict with each other.
4. **Borrowing the whole arena twice fails, but only for write results.** `make(*arena)` twice is rejected while the first result is in use, if the results are `&T`. Since slice 14, it is accepted for `*T` results. (Corrected on 2026-12-21, see `reference-rules.md`, K3.)
5. **A program that prints a broken function is always rejected,** even when it never calls it. So the broken arena templates test the body check, not the call site.

## Slices 11, 12 and 13: early exits, errors, unions and recursion (2026-12-20)

Status: done. 1,000,000 programs up to slice 11, 1,000,000 up to slice 12, and 1,000,000 with all thirteen slices found no hole.

The work was split as for slices 9 and 10. I wrote the syntax and two specs. Three subagents then built the checker, an independent interpreter, and the generator in parallel.

### Findings

1. **An `errdefer` must not free a value that a failing call already owns.** In `errdefer free(b); ... try step(^b, a);`, the failing call owns `b` and frees it on its own path. Then the caller's `errdefer` frees it a second time. The checker rejects this with R4, and the interpreter reports it too. Zig has the same trap, without a check. In Matcha, an `errdefer` only fits values that stay in the function.
2. **An error leaves a statement in the middle.** In `take(try f(), ^b)`, `b` is not moved yet when `f` fails. The checker builds the error edge right after the failing call, not after the statement, so a leak there is found.
3. **A reference copied out of a case that never is active points nowhere.** Two crashes of the checker came from `match` arms of a case that no path makes active. Such an arm never runs with this value. The checker now treats a reference without a holder as pointing nowhere. If that ever hid a real access, the interpreter would report it, so the fuzzer would see it.
4. **Leaving a `drain` loop early is rejected** when the remaining elements own something. Nothing consumes them. The interpreter frees them, so the rule is only stricter than needed.
5. **A `File` cannot be a payload of a union.** `match` gives only references, so nothing could ever close it.
6. **Recursion needed no rule.** The checker uses only the callee's signature at a call. A call site that runs many times gets one fresh place under a `new` arrow, which is stricter than needed, but sound.

### Checking the test itself

| Planted bug | Found after |
|---|---|
| `errdefer` also runs on a normal exit | 3,309 programs |
| A `match` binding holds no loan, so the union can be reassigned while it is in use | 166 programs |
| A plain arena arrow `-> a.*` counts as `new` at the call | not found in 1,000,000 |

The last one is not reachable with the generated programs. The only arena functions with plain arrows really return new values, so treating their results as new places is not wrong for any of them. Recursion has no code of its own in the checker, so there was no recursion-specific bug to plant. Slice 13 is therefore checked only by the million programs, and not by a planted bug.

### Coverage

In 2,000 generated programs:
- 349 declare a function that can fail.
- 110 use `try`.
- 299 have an early `return`.
- 80 use `errdefer`.
- 264 use `match`, and 247 use `match &`.
- 52 hold a binding after the `match` and then reassign the union.
- 137 call a function from itself.

### Left out and weak spots

1. Closures never contain exits, `match` or `try`.
2. Payloads are only `int`, `Box<int>` and `*Point`. There is no `&` payload and no union inside a structure or list.
3. An assignment of the same case writes the payload in place in the interpreter. So a `match` binding that is still in use conflicts with it, and the interpreter reports a shared write. The checker treats every assignment as a write to the whole union, which is right here. (Corrected on 2026-12-21: this was listed as only strict.)
4. The generator never writes a function that returns an existing arena value under a plain arrow. So that part of R44 is tested only by hand-written tests.

## Slices 14 and 15: precise call results and closures that capture places (2026-12-20)

Status: done. 1,000,000 programs with all fifteen slices found no hole. Both slices came from the readability test in `experiments/readability-test`.

### Slice 14: a call's result holds only what its arrows name (R52)

The trigger was pair 09 of reading round 2. A function says `-> stock.*.counts`, and the caller passes `&keeper.*`. All three Matcha readers trusted the arrow, but the checker rejected `keeper.*.total = tally;` while the result was used.

The cause was not the result's target, which already pointed only into `depot.counts`. The result also kept the reborrow's write loan on the holder `keeper`. The fix:
1. A borrow passed to a call ends with the call.
2. The holders that the result was reached through stay in use with a new loan kind, `keep`. Such a loan keeps a holder's own loans active, but conflicts with nothing itself.

Pair 09 is now accepted, as the readers expected.

### Slice 15: closures capture places (R53)

A closure now captures each path it uses, such as `counter.*` or `stats.hits`, instead of whole names, as Rust has done since its 2021 edition. `src/captures.ts` computes the paths, and the checker and the interpreter both use it.

Results:
1. A closure can write through a captured `val` write reference without `[^…]`.
2. Two closures over different fields of one structure no longer conflict.
3. The interpreter agent found a bug in `captures.ts`: a field after an index stayed in the path (`s[0].x` gave `s.x`). Now an index ends the path.

### Checking the test itself

| Planted bug | Found after |
|---|---|
| Captured targets hold only `keep` loans (slice 15) | 87 programs |
| Write captures hold shared loans (slice 15) | 57 programs |
| Each argument borrow ends before the next argument (slice 14, in a copy without field arrows) | 1,781 programs |
| Call results keep no holders in use (slice 14) | 855,253 programs |

The last one was found, but late. The generator rarely builds a case where a kept holder matters.

### Left out and weak spots

1. A direct borrow such as `&keeper.*.count` still locks `keeper` while it is used. Only a borrow passed through a call ends early.
2. A result still keeps every holder it was reached through, also those beyond the named field. Dropping that may be sound, but it is untested.
3. Field arrows come only from ten written functions in the generator.

## Slice 16: recursive structures (2026-12-20)

Status: done. 1,000,000 programs with all sixteen slices found no hole.

### What was wrong

A type that refers to itself through a reference or a box, such as a chain of nodes or an owned tree, crashed the checker: every walk over types looped forever.

### The design

1. **Summary places.** Where a path enters a type that already occurs earlier on it, the deeper part becomes one abstract place, such as `node.*.next.Next.**` for every deeper node, or `tree.Branch.box**` for every fork of a tree.
2. **Like list elements.** A summary place works like `l._` (R28): stores into it merge, and it overlaps what it summarizes. `normalizeSegments` in `types.ts` gives every path one finite name.
3. **R55: `.*` at the end of an arrow is transitive.** `last(node: *Node): *Node -> node.*, node.*.*` returns the first node or any node it leads to.

### A finding about plain arrows

The generator agent noticed that the checker accepted `item q(q0: *Pair): *Point -> q0.* = { return q0.*.start; };`. The result points past the pair, through the reference in `start`. There was no hole: the callers rejected every probe, but for the wrong reason. The rule is now settled:

1. **A plain arrow stays inside the value.** `-> q0.*` means inside the pair, not through its references. The callee checks R21 and R22 with `isWithinInline`.
2. **Only `.*` at the end of an arrow crosses references,** transitively. `-> q0.*.*` allows the point that `start` refers to.

### Checking the test itself

A planted bug made stores into summary places drop old targets instead of merging. **Neither the million programs nor the hand-written tests found it.** The reason is in the test programs:
1. The generated trees hold only integers, so no reference ever sits inside a summarized part.
2. Chains of nodes live in arenas, where stores merge anyway.

So the merge into summary places was untested at first.

**Closed on 2026-12-20.** The generator and the hand-written tests now build `RefTree`, an owned tree whose leaves are references (`Spot: *Point`).
- Three new hand-written tests fail under the planted bug. For all three, the interpreter reports a real write while a reference is in use.
- In four fuzz runs, the planted bug was found after 25,499, 13,851, 27,847 and 39,464 programs.
- Only about 6% of programs contain a `RefTree`, so the hit rate is modest, but the merge is now tested.

### Where the checker is stricter than needed

1. All forks of a tree that come from boxes are one place, so references to the left and the right subtree conflict.
2. A cursor walk such as `cursor = *fork.*.*.left` is rejected, because a direct borrow locks the name it went through (the limit of R52). A recursive function can walk the tree instead.
3. Cycles of write references are not tested.

## Holes found by the review of reference-rules.md (2026-12-21)

Status: four holes fixed. The fourth one came up while fixing the third, and R56 (slice 17) closes it. An independent review wrote about 127 probe programs. The checker accepted eight of them, and the interpreter broke them at run time. They come from three holes. `tests/review-holes.test.ts` has a regression test for each case. Every rejection test fails without the fixes. `RULES.md` states the corrected rules in "Corrections from the review".

### Hole 1: a call result could not be followed into list elements (R24, R28)

1. The callee allowed a result under a plain arrow `-> l.*` to point at an element `l.*._`, because an element is inside the list.
2. The caller resolved the result to the whole list and then narrowed it to the referenced type. `narrowToType` stepped into fields and boxes, but not into list elements. So the result narrowed to nothing.
3. A read through the result lost its references, and a store through it was dropped. Example: `firstOf(*refs)` returned `*s[0]`. A write to the target of that element was accepted while a copy of it was still in use.
4. Fix: `narrowToType` steps into `l._` too. Probes: `FN3-list-narrow-hole.mt`, `FN3-list-narrow-hole3-write.mt`, `FN3-struct-list-field-hole.mt`. The checker now rejects them with R8 on the line where the interpreter fails.

### Hole 2: stores through write references inside parameter values were not checked (R22)

1. The check at each exit of a body looked only at holders under `<parameter>.*`.
2. A `^` parameter or a closure parameter can hold a write reference, as in `^lever: Lever` with `handle: &*int`. A store through `lever.handle.*` changes memory of the caller. So a reference to a local could be stored there. The caller read it after the call.
3. While fixing this, two more cases came up with the same cause. The check allowed an arrow for every holder under `<parameter>.*`, also behind a second reference: `lever.*.handle.*` under the field arrow `handle -> other.*`, and `writers.*._.*` under a whole arrow. The caller adds an arrow's targets only to the holders directly inside the place behind the parameter, so the other holders kept their old targets.
4. Fix: the check covers every holder behind a reference that a parameter's value holds. An arrow applies only to holders directly inside the place behind the parameter's own reference. Every other holder must keep its old target. Probes: `FN5-owned-box-param-store-hole.mt`, `FN5-owned-struct-param-store-hole.mt`, `FN5-owned-struct-param-store-outer.mt`, `CL4-closure-param-store-hole.mt`, and the two new cases in the tests. `FN5-owned-list-param-store-hole.mt` was already rejected with R2, because a `^` list cannot be written.

### Hole 3: generic calls skipped the closure type checks (R32, R35)

1. `getGenericCallType` compared argument types with `unify` and `isSameType`. It did not use `isAssignable`, which checks what a closure owns and writes. It skipped R32 and the check that `^` needs a place.
2. So a generic function could take a writing closure as a `*(int) => unit` parameter and call it while the caller still read it (`CL3-generic-read-param-writing-closure.mt`).
3. While fixing this, one more case came up. `put<T>(^value: T, slot: &T -> value.*)` bound `T` to a writing closure from the first argument. The second argument pointed at a variable of a reading closure type. The body stored the writing closure there.
4. Fix: after the type parameters are inferred, each argument gets the checks of a plain call, with the inferred types. A write reference parameter whose target contains a type parameter needs an argument whose target can take the stored values. `GN2-T-write-ref-unique.mt` now fails with the type rule at `^&a`. It was rejected with R9 before.

### Checking the test itself, for holes 1 to 3

1. All 127 probes ran before and after the fixes. Nine verdicts changed: the eight accepted probes are now rejected, and `GN2-T-write-ref-unique.mt` is rejected by the type rule instead of R9. No probe is accepted while the interpreter reports an error.
2. All 135 examples in `reference-rules.md` still give the verdicts that the document states (`scripts/spec-examples/verify.sh`).
3. 200,000 generated programs on 12 processes found no hole. The fuzzer had missed all three holes before.

### Closed: closures that leave a call lose their loans (R56)

Found while fixing hole 3. Closed on 2026-12-21 by R56 in `RULES.md` ("Slice 17: closures that leave a call"). `tests/closure-results.test.ts` has the regression tests.

1. A function type had no reference paths (`listReferencePaths`), so a result or an arrow never covered the captures of a closure. The caller dropped what the closure points at.
2. Examples: `pass(^value: (int) => int)` that returns its parameter, a generic `pass<T>`, and `keep<T>(list: &List<T> -> kept.*, ^kept: T)` with a writing closure. After `var g = pass(^reader);`, a write to a place that `reader` captured was accepted, and `g(1)` then read it.
3. Decision: a value of a function type holds references, like a value of a type parameter. A closure result needs an arrow, `.*` at the end of an arrow on a closure means wherever its captures point, and the caller gives the result the loans of the argument's captures with their kinds.
4. Fix in `src/types.ts`: `listReferencePaths` counts a function type, and an arrow may end with `.*` on a closure parameter. Fix in `src/checker.ts`: `createParameterState` gives a closure parameter the unknown target `value.*`, `resolveArrowInCallee` resolves `value.*` there, `resolveArrowInCaller` takes the captures of the argument without narrowing and keeps their loan kinds, and `narrowToType` keeps places inside a closure.
5. The last change closes a second gap with the same cause. A callee could call a closure parameter `f: () => **int`, follow the result, and store it through a write reference parameter. The narrowing dropped the target `f.*`, so R22 saw a reference without targets and accepted the store without an arrow.
6. Probes. Four probes written while fixing hole 3 were accepted and broke at run time. All four are rejected now: `closure-through-generic-result.mt` (R9), `reader-through-generic-result.mt` (R8), `closure-in-generic-list.mt` (R9) and `reader-through-plain-result.mt` (type rule: the result needs an arrow; with `-> value.*` it is R8 on the line where the interpreter fails). `closure-through-plain-result.mt` now fails at the missing arrow on line 1 instead of the closure type on line 8. None of the 127 review probes changed its verdict.
7. Strictness: a function that returns a closure needs a parameter to name in the arrow, even when the closure captures nothing.

### Checking the test itself, for R56

1. Every rejection test in `tests/closure-results.test.ts` fails without the fix.
2. The generator has a new operation: it passes a reading closure through `c4(^c4a: (int) => int): (int) => int -> c4a.*`, or a reading or writing closure through the generic `c3`, then writes or reads the captured counter before or after it calls the closure that came back.
3. With the caller part of the fix removed, 300,000 generated programs found the hole after 297 programs in one process, through `c4`.
4. With the fix, 300,000 generated programs on 12 processes found no hole. All 170 examples in `reference-rules.md` still give their stated verdicts.

## Slice 18: direct borrows keep their path (2026-12-21)

Status: done. 300,000 generated programs on 12 processes found no hole. `RULES.md` states R57 in "Slice 18: direct borrows keep their path". `tests/direct-borrows.test.ts` has the tests.

### The problem

A direct borrow was stricter than the same borrow through a helper function. `val held = &keeper.*.count;` took a unique loan on `keeper`, so `keeper.*.total = 5;` was rejected while `held` was in use. `val held = countOf(&keeper.*);` took only a `keep` loan on `keeper` (R52), so the same write was accepted. Rust does the opposite: it accepts the direct version and rejects the helper version.

### The change

1. A borrow in the code takes a loan of its own kind on its target, and only `keep` loans on the holders on its way. That covers `&place`, `*place`, `items`, `mutableItems`, and the bindings of `match` and `for`. Closures already worked this way (R53).
2. A value that leaves its place as a whole has its loans checked again, like an access (`checkLeavingLoans` in `src/checker.ts`). That is a copy, a move, a borrow of the place itself, a captured place, or the old value of `replace`.
3. An access through a holder is no longer exempt from a parent that may have been reached through that holder (`collectExempt`).

### Four holes in R52, found by hand

While checking the soundness of R57, four programs came up that the checker accepted and the interpreter broke. All four use a call result, so R52 already had these holes before this slice. Each one gives the parent holder's whole write access to a new owner while the call result is in use:

1. **A move into a call.** `val held = countOf(&keeper.*); poke(keeper); held.* = 3;`. `poke` writes `depot.count`.
2. **A borrow of the holder itself.** `pokeThrough(&keeper)`, where `pokeThrough(outer: &&Stock)` writes `outer.*.*.count`.
3. **`replace`.** `val old = replace(&keeper, &spare); poke(old);`.
4. **A cycle of parents.** `val held = pass(&keeper.*); keeper = pass(&held.*); held.* = 3; keeper.* = 2;`. `held` still listed `keeper` as its parent, so the write through `held` was exempt from the new `keeper`, which was derived from `held`.

R52 decision 4 said that a holder can be moved while the result is in use, because a name that the holder moves into still conflicts with the result. A callee is not such a name. Changes 2 and 3 above close all four holes. With a direct borrow, the old unique loan on the holder hid these cases. Without changes 2 and 3, R57 would have opened them for every direct borrow.

### Verdicts that changed

1. Probes: 36 programs written for this slice, not kept in the repository. 14 changed their verdict, and no probe is accepted while the interpreter reports an error.
   - Now accepted (8): a write through the holder to another field, for a direct borrow, `items` and `match`. A new value for the holder, and the end of the holder's block. A `for` binding kept after the loop, for a read slice and a write slice. A new value for a read reference that a read borrow went through.
   - Now rejected (4): the four R52 holes above.
   - Moved (2): the cycle with direct borrows now fails on line 5 (the write through `held`), not on line 4 (the new value for `keeper`). An `append` after the loop while a kept `for` binding is in use now fails with R8 at the `append`, not with R10 at the later read.
2. Existing tests whose expectations came from the old rules:
   - `tests/precise-calls.test.ts`: a move of the holder while a call result is in use is now rejected on the line of the move (4), not on the later write through the moved name (5). The test is renamed to "rejects with R9 when checking a move of the reborrowed reference while the result is in use".
   - `tests/arenas.test.ts`: "rejects with R9 when checking a function with a plain arrow into the arena that is called twice" now fails on line 7 instead of 8. The second call copies the `*Arena` handle while the first result holds a unique loan on the whole arena. That matches K3 in `reference-rules.md`, where the second `make(*arena)` is rejected.
3. `reference-rules.md`: K1, K2 and K13 are accepted now, and so is the third example of the old LK4.

### Checking the test itself

1. In `tests/direct-borrows.test.ts`, 15 of 34 tests fail without the change: the rejection tests for a call result, the two cycle tests, the `append` after a kept `for` binding, and every acceptance test for a direct borrow, `items`, `match` and `for`. The other tests pin behavior that did not change.
2. A planted bug made direct borrows take no loan on their target places, only the `keep` loans. 200,000 generated programs on 12 processes found it after 12 programs in one process: `val v4 = *v3.*.from; v3.*.from.y = 1; val v5 = v4.*.y;`.
3. A second planted bug turned off the check of leaving values. The fuzzer found it after 925 programs in one process: a move of the holder into `k2(v5)` while `val v6 = &v5.*.to` was in use. So the generator reaches the new check. It did not find the four R52 holes before, because the call results of the generator rarely meet a move of the holder.

### Where the checker is stricter than needed

1. A holder cannot be moved, copied or borrowed as a whole while a reference reached through it has a conflicting loan. That is stricter for call results than R52 decision 4, and the same as Rust.
2. In a function body, the target of a parameter `keeper` is the place `keeper.*`, which counts as inside `keeper`. A write through `keeper.*` overlaps every loan behind it, so R57 and R52 do not help for parameters inside a function body (K15 in `reference-rules.md`).
3. `create` still takes shared loans on the holders on its way to the arena.

## A checker that did not terminate (2026-12-21)

During slice 18, two parallel fuzz runs each had one worker that ran for more than three hours at full CPU, instead of about two minutes. Both runs started while the checker was being changed, so the cause was most likely an intermediate version. The final version passed 200,000 programs without it.

**What changed.** The fixpoint in `checkUnit` now has a step limit. A program that needs more than 200,000 steps throws "internal: the fixpoint over states did not converge". So a checker that does not terminate now shows up as a normal failure with a shrunk program, not as a hang. Termination is part of soundness: a real compiler must always give a verdict.

**Also.** The differential test inside `npm test` had vitest's default limit of 5 seconds. Under load, 2,000 programs take longer, so the test now has its own limit of 2 minutes.


### The cause (found later on 2026-12-21)

The final version of slice 18 did not terminate either: generated program 41030 ran for hours. The loop was not in the new code that follows chains: `checkLeavingLoans` and `collectAncestors` already had visited sets. It was the fixpoint itself. A holder key grew longer on every pass through a loop, so the state never stopped changing. The step limit did not help: the state grew with every step, and each step got slower. After 4,600 steps a state had 1,900 holders and a description of 1.3 MB, so 200,000 steps would take hours.

The shrunk program:

```
var v2 = List(0);
var v3 = items(v2);
for v5 in v3 {
    var v7 = [^v2] () => v5;
    val v9 = v7();
    append(v2, v9.*);
}
```

1. The closure `v7` holds its captures at its own paths: `v7.v5` for the borrow of `v5`, and `v7.v2._...` for the holders of the moved list.
2. The result `v9` points into the closure, because the closure may return a reference into its captures (R56). So `v9.*` reads the cells `v2._` and `v7`.
3. `readTypedValue` read the holders of `v7` at their own paths, relative to the closure. The value of `v9.*`, an `int`, came back with references at `v5` and `v2._.v5`.
4. `append` stored them under `v2._`: the keys `v2._.v5` and `v2._.v2._.v5`. They are no places: an `int` has no field `v5`.
5. The next pass moved `v2` into the closure again, with these keys, and the closure call brought them back one level deeper.

**The fix.** A closure that a reference points into stands for any value it holds, like a whole arena for one of its cells (R43). So `readTypedValue` no longer reads the closure's holders at their own paths. Each reference path of the read type gets all holders of the closure. A value without references, such as an `int`, gets none. The checker rejects the shrunk program with R4 on line 4, and the interpreter reports a use after a move on line 6. Two variants that also ran forever now terminate with the right verdict: one is accepted, one is rejected with R8. They are in `tests/termination.test.ts`.

**Finite by construction.** The fixpoint terminates if the state before a node only grows, which `mergeStates` makes sure of, and if every path in a state comes from a finite set. Two checks now make sure of the second part:

1. After every step of the fixpoint, `createPathGuard` checks every key, target, loan and parent in the state. Each segment must be a step that the type before it has, up to a closure, a value of a type parameter or an arena, where the checker knows no types. The path must also be normalized (R54). Otherwise the checker throws an `internal:` error. Without the fix, this check stops the shrunk program after 0.1 seconds with "the state holds the path 'v2._.v5', but the type int has no step 'v5'".
2. `normalizeSegments` throws an `internal:` error for a path with more than 64 segments. So a path behind a closure or an arena is finite too, and so is every search over paths that relies on R54: `listReferencePaths`, `narrowToType`, `listReentries` and the arrows in a callee.

Every other walk over holders, parents, targets or nodes already had a visited set, or is a fixpoint that only adds to finite sets: `computeNamesInUse`, `collectAncestors`, `checkLeavingLoans`, `collectReachable`, `markReachableUses`, the targets of a closure call, the liveness of names, and `findNextUseLine`. Before the path guard was added, 200,000 generated programs ran with it as a test, and no path broke it.

## Two holes in the exemption of R9 (2026-12-22)

Codex reviewed `core-model.md` and named the exemption of R57 as a risk: possible parent links do not prove a permission after a merge. A search over small programs then found two real holes. One million fuzz programs had not found them.

**Hole 1: a merge of two directions.** In one branch, `w` was reached through `r`, by way of `m`. In the other one, `r` was reached through `w`. The checker accepted `r.* = 2` while `w` was in use.

```
var x = 1;
var z = 3;
var r = &x;
var w = &z;
var m = &z;
if ? {
    m = &r.*;
    w = &m.*;
    m = &z;
} else {
    w = &x;
    r = &w.*;
}
r.* = 2;
w.* = 3;
```

1. Parent links were names. `w` had the parent `m`, and `m` had the parent `r`. The new value of `m` broke this chain.
2. So the merge knew "r was reached through w" and no longer knew the other direction. The test for the other direction in `collectExempt` found nothing.
3. A version with a tree in a `Box` was a use after free: the write through `r` freed the memory that `w` pointed into.

**Hole 2: two elements of one list.** No branch is needed. All elements are one holder `values._` (R28), and an access through a holder is exempt from itself.

```
var x = 1;
var y = 2;
var values = List(&x, &y);
val slice = mutableItems(values);
slice[1] = &slice[0].*;
slice[0].* = 2;
slice[1].* = 3;
```

**The fix.** R58 replaces the parent links in the exemption with permits, which must hold on every path. R59 rejects a store that puts two related write references into one summary.

**What it costs.** The enumeration of 887,835 small branch programs has no hole left. It had 212 before. The checker accepts 173,352 of these programs, and it accepted 169,831 before. In a random search with lists, loops and calls, the checker now rejects about 6 percent of the programs that it accepted before. That search stores into list elements much more often than real code. Almost all of these programs break R59, mostly with `slice[0] = &slice[0].*;` (K16 in `reference-rules.md`).

**Why the fuzzer missed them.** It never built a chain of three write references in two branches, and it never stored a reborrow of one element into another one. `applyCrossedBorrowOperation` in `src/generator.ts` now does both.

## Four more holes in the old checker (2026-12-22)

The new checker rejects these programs. The old checker accepted all four, and each one breaks at run time.

1. **A function unhooks a node.** After `first.*.next = second.*.*.next;`, the first node points at the third one. The signature does not say so. Inside the function, all nodes after the first one are the same summary place, so the old rule "it points where it pointed before" holds. See `examples/verdicts/chain-unhooks-a-node.mt`.
2. **A function calls a closure twice.** `val a = action(); val b = action();` with `action: &() => *int`. The type of the parameter does not say that the closure writes, so the old checker counts the second call as a read. See `examples/verdicts/closure-twice-in-function.mt`.
3. **A closure writes through a reference that was moved in.** `[^w] () => { w.* = 8; }` did not count as a closure that writes. The error was in the type pass, which both checkers used. It is fixed there (`writesCaptures()` in `src/captures.ts`). See `examples/verdicts/closure-moved-writer.mt`.
4. **An error in the middle of a statement loses a value.** In `two(^b, try may())`, the box is already moved out of `b` when `may` fails. Nobody frees it. The old checker looks only at names when an error leaves a function, not at the values that the statement has made so far. See `examples/verdicts/free-lost-argument.mt`.

## The old checker is replaced (2026-12-22)

The checker for `path-model.md` replaced the old one, which followed the rules in `RULES.md`. The last version of the old checker is `src/checker.ts` at commit `afbfd51` of [pull request 77](https://github.com/mario-nowak/matcha/pull/77). Slices and rules above this section describe the old one.

1. **The old tests ran through both checkers.** They hold 384 programs. 377 of them got the same verdict.
2. **Six safe programs are accepted now.** Three of them write to another field, or use a holder, while a borrow through that holder is in use. The other three use cells of an arena.
3. **One safe program is rejected now.** A function returns the right subtree of a fork, and the caller writes the left one. This is fixed since then, see "A more precise fold".
4. **The examples of `reference-rules.md`** have 178 verdicts. Seven rejections became acceptances, and nothing else changed except some line numbers.

## Two holes in the new checker (2026-12-22)

Both were in the checker that replaced the old one. The old checker rejected the first kind.

1. **An overwritten reference took the places behind it along.** `walk` stores `c` behind `a.*.near` and then gives `a.*.near` a new target. The checker forgot the store, so the signature did not have to mention it. The place behind the old reference belongs to the caller and still exists. The fix is in `removeReferences()`. See `examples/verdicts/call-write-then-retarget.mt`.
2. **A field called `own` was no reference.** `own` was also the internal step for values in a closure. A reference in such a field disappeared from the state. Internal steps now have names that no program can write, such as `^own`. See `examples/verdicts/call-field-named-own.mt`.

**Why the attacks missed them.** No generator let a function store something behind a reference and then overwrite that reference. And no generated field was called `own`. `createSignatureSource` in `src/growing-generator.ts` now builds random bodies with random arrows, and the caller looks at everything that the function could change. It finds each hole within a few hundred programs.

**How they were found.** By trying a more precise fold for recursive types. That version broke at once, and the smallest program that broke it also broke the committed checker.

## A more precise fold (2026-12-22)

After `val right = rightOf(*pair);`, the caller could not write `pair.left`. A fold replaced the path from the first step into a recursive type, so `pair.right` and `pair.left` were both "some subtree".

**The change.** The first step stays exact, and everything behind it is one fold: `pair.right`, and `pair.right.~Tree` for a deeper part. Names and places now use the same fold. Before, there were two kinds.

**A wrong version on the way.** The fold must give the same path if a path is folded in parts, because a function folds its part and the caller folds the rest. The first version did not, for a type with one cycle through a reference and another one inside the value. Its paths could also grow without end. The random programs did not show it. `tests/paths.test.ts` now tests this property with random types.

## The checker no longer knows arenas (2026-12-23)

`Arena` was built into the language of the prototype, and the checker had rules for it. Now it is ordinary code (`src/library.ts`):

```
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
```

1. **The rules moved from the type to the `new` arrow.** Any structure can own new places, also one that contains an arena. See `examples/verdicts/new-*.mt`.
2. **A trusted function has no body.** The author promises that the place is new. The checker cannot see that.
3. **Nothing changed for the old programs.** All 150 examples have the same verdict, for the same rule, on the same line. So do the 178 examples of `reference-rules.md`.
4. **One restriction is gone.** An arrow on a read reference to an owner is allowed. Without it, helper functions could not build a syntax tree whose names point into the source text.
5. **A generic function can stand after its first call.** The type pass used to need it before.

## Arrows reach behind references (2026-12-23)

A function that changed a reference behind another reference could not say so. So a recursive function could not add types to a linked syntax tree. Now an arrow without a field covers everything that the function can change, and an arrow with a field covers this field of every value of the same type (section 6 of `path-model.md`).

1. **One old verdict changed.** `stash(writers: &List<&*int> -> other.*, other: *int)` is an honest signature now. The program is still rejected, but in the caller.
2. **The plain arrow alone was too coarse.** With several fields of the same type, all of them counted as changed (`examples/verdicts/deep-one-name-is-coarse.mt`). The arrow with a field solves this.
3. `createDeepSource` in `src/growing-generator.ts` builds functions that change a chain at any depth, with arrows that are sometimes wrong. It finds both planted bugs within 200 programs.

## Arrows and brackets, and a hole (2026-12-23)

The notation changed. `->` says where a reference points, and `[...]` gives a type the places that it needs inside. Arrows on parameters, arrows with a field, and `.*` at the end of an arrow are gone. Section 6 of `path-model.md` has the rule.

1. **A hole in the old checker.** A function moves a cursor to the next node of a list whose nodes own each other. The next node is a part of the first one, so the old check said "it still points where it pointed before", and the caller heard nothing. Then the caller could free the node under the cursor. See `examples/verdicts/name-cursor-moves-deeper.mt`. The hole was found while thinking about the new rule, not by an attack.
2. **The first version of the new rule had a hole too.** All references in a tree share a name, so the check allowed a function to make a second way to a leaf. `examples/verdicts/tree-shares-a-leaf.mt` showed it at once. Now a function can move references inside one name, but it cannot make a second way to a place that the caller can still write.
3. **A special case is gone.** The model had a rule of its own for functions that move references between the nodes of a chain. The names cover it.
4. **More programs are possible.** A value parameter that holds a write reference can say that the function stores something behind it (`name-in-a-value-parameter.mt`). A function can unhook a node of a chain. A name can stand for an arena, so a function can hang a new node into an old one (`name-arena-links-into-a-node.mt`).
5. **Some programs are lost.** A name covers the whole target of a reference. So a function that stores `source.*.total` locks all of `source.*` in the caller. A signature cannot say "only the first node" either, but the old checker could not do that in a chain.
6. **The signatures of the five real programs got shorter,** and each one is exact. The syntax tree needs two names, `nodes` and `source`.
7. **All old examples were translated by a script,** and their verdicts were compared. 144 of 149 had the same verdict for the same rule. The other five have a signature that means something else now.
8. **No hole in 520,300 random programs** after the change: 160,300 from `scripts/hunt.mjs`, and 360,000 from `npm run fuzz`. Two planted bugs need many programs of the right kind, so `examples/verdicts` holds a small program for each.
