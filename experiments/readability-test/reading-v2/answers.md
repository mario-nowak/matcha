# Answer key, round 2

Readers never see this file.

## How the key was made

1. Questions 1 and 2 come from the tools. Matcha: `npm run check -- <file>`, run in `experiments/reference-checker`. Only the `checker:` line counts. The `interpreter:` line runs one path, with every `?` false, and is shown because the command prints it. Rust: `rustc 1.96.0` with `--edition 2024 --crate-type lib --emit=metadata -A dead_code`. A library crate never calls `main`, so `-A dead_code` hides the warnings that every function is unused. The line `exit code: N` is added by the shell.
2. Question 3 comes from probes, not from opinion. For each candidate place, a copy of the program ends at the `// MARK` line, writes the place, and then uses the marked reference once. A rejection means that the marked reference can point into the place.
3. Each rejected probe has a control: the same copy without the later use. Every control is accepted. So each rejection comes from the marked reference, not from something else in the program.
4. For a program with an error, the probe copy ends before the error line, because every `// MARK` line comes before the first error.
5. A whole-variable write overlaps every field. So when only a field conflicts, the key names the field. When every probed field of a variable conflicts, the key names the variable.
6. A probe writes a whole variable where it can. A list is written with `append` or `push`, which is a write to the whole list. Pair 09 writes the two fields of `depot` one by one, to show that the arrow `-> stock.*.counts` does not narrow the conflict to `depot.counts`.
7. `probes/probe.py` builds every probe and control, runs both tools, and writes `probes/results.json` and `probes/controls.json`. The probe files are in `probes/`, named `NN-place.mt` and `NN-place.rs`, with `-control` for the controls.
8. Every program with an error was also checked with the error line removed. Both tools accept that copy, so each program has exactly one error.

## Scoring

1. Question 1 is correct if the answer matches the tool.
2. Question 2 is correct if the line number matches. For an accepted program, the correct answer is `-`.
3. Question 3 is correct if the set of places is exactly the key's set for the reader's language. Score a whole variable as equal to the list of all its fields. Record partial answers too: places missing and places too many.

## Traps

Each pair uses at least two of these traps. Each trap appears in at least two pairs.

| Trap | Meaning | Pairs |
|---|---|---|
| 1 | Reborrows: `&w.*` in Matcha, implicit reborrows in Rust | 01, 07, 09 |
| 2 | References stored in structures, then read through a chain of two or more references | 02, 05, 10 |
| 3 | A function with two or more arrows or lifetimes, where only one argument flows into the result | 01, 06, 12 |
| 4 | A reference that is used again many lines later | 01, 02, 03, 09, 11 |
| 5 | A loop or branch, where a reference may point at different places on different paths | 04, 08, 11, 12 |
| 6 | Closures that capture by reference | 03, 08 |
| 7 | Generic functions with a `T` that is a reference at the call | 05, 06 |
| 8 | A structure with references in two fields, where a write to one field's target is allowed and a write to the other is not | 04, 07, 10, 11 |

## Summary

| Program | Topic | Traps | Verdict | First error: Matcha / Rust | Question 3: Matcha | Question 3: Rust | Question 3 agrees? |
|---|---|---|---|---|---|---|---|
| 01 | A reborrow passed to a function with two reference parameters, where only one flows into the result | 1, 3, 4 | accepted | - | `ship` | `ship` | yes |
| 02 | References stored in structures, read through a chain of references, and used again many lines later | 2, 4 | one error | line 29 / line 32 | `home` | `home`, `shop`, `home_label`, `shop_label` | **no** |
| 03 | Closures that capture by reference and are called again many lines later | 6, 4 | one error | line 26 / line 27 | `scores`, `limit` | `scores`, `limit` | yes |
| 04 | A reference that may point at different places after a loop with a branch, stored next to a write reference in one structure | 5, 8 | accepted | - | `first`, `second`, `note` | `first`, `second`, `third`, `note` | **no** |
| 05 | A generic function whose `T` is a reference at the call, with a list of references in a structure | 7, 2 | accepted | - | `depot`, `market` | `depot`, `market`, `harbor` | **no** |
| 06 | A generic function and a plain function with several reference parameters, where only one flows into the result | 7, 3 | one error | line 29 / line 33 | `north`, `south`, `targets` | `north`, `south`, `targets` | yes |
| 07 | A structure with a write reference and a read reference, and reborrows of the write reference | 1, 8 | one error | line 25 / line 29 | `cursor` | `cursor`, `ruler` | **no** |
| 08 | Closures that capture a reference that points at one of two places after a branch | 6, 5 | accepted | - | `low`, `high`, `bound` | `low`, `high` | **no** |
| 09 | A reborrow of a write reference, with a result that is used again many lines later | 1, 4 | one error | line 27 / line 30 | `depot` (both `depot.counts` and `depot.total`) | `depot` (both `depot.counts` and `depot.total`) | yes |
| 10 | References stored in structures and read through a chain, in a structure with a write reference field and a read reference field | 2, 8 | accepted | - | `mill` | `dock`, `mill` | **no** |
| 11 | A structure with a write reference field and a read reference field, where the read field changes on one path, and a use many lines later | 8, 5, 4 | one error | line 25 / line 28 | `config`, `fallback` | `jobs`, `config`, `fallback` | **no** |
| 12 | A function with two lifetimes, where only one argument flows into the result, called in a loop with a branch | 3, 5 | accepted | - | `road`, `rail` | `road`, `rail` | yes |

Six pairs are accepted (01, 04, 05, 08, 10, 12) and six have one error. Every pair has the same verdict in both languages, and the error is on the same statement.

Question 3 disagrees in 7 pairs (02, 04, 05, 07, 08, 10, 11):

1. One lifetime for a structure (04, 07, 11): idiomatic Rust gives a structure of references one lifetime. A use of one field keeps the loans of every field alive. Matcha arrows follow each field.
2. One lifetime for nested references (02, 10): `&'a Label<'a>`, or two pins of one `Board<'a, 'b>`, put several targets into one lifetime. A reference copied out of one of them keeps all of them borrowed in Rust. In Matcha, a copy takes over the arrow of its source only.
3. One lifetime for all elements of a list (05): a reference pushed into a `Vec<&'a Point>` later joins the lifetime of a result that was taken before the push. A Matcha arrow `-> values[_].*` is resolved at the call.
4. Closure captures (08): a Matcha closure captures the name `bound`. A Rust closure captures the place behind the reference, so a new value for `bound` is allowed. Here Matcha is the stricter language.

## Found while building the programs

The prototype is stricter than needed at one more spot. A call result whose arrow follows references stored behind a reference argument keeps that reference in use, although the result points past it. Example: with `val planner = *route;` and `val start = first(items(planner.*.stops));`, where `first` has the arrow `-> values[_].*`, the checker rejects `append(route.stops, *harbor);` while `start` is in use (R8: `planner` is still in use). The interpreter finds no violation, and rustc accepts the same code. The same call with `items(route.stops)` is accepted. The non-generic arrow `-> values[_].*` on `[]*Point` behaves the same. Pair 05 avoids this spot: it calls `first(items(route.stops))`.


## 01

Topic: A reborrow passed to a function with two reference parameters, where only one flows into the result. Traps: 1, 3, 4.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `ship` |
| Rust | yes | - | `ship` |

### Matcha: `npm run check -- ../readability-test/reading-v2/01.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/01.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 01.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 21, Rust line 25), adds the write below, then uses the marked reference once: Matcha `val probeUse = push.*.x;`, Rust `println!("{}", push.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `ship` | `ship = Body { position = Point { x = 1, y = 1 }, velocity = Point { x = 1, y = 1 } };` | **rejected**: rejected by R9 at line 22: 'ship' is used while the write reference 'pilot' into it is still in use | `ship = Body { position: Point { x: 1, y: 1 }, velocity: Point { x: 1, y: 1 } };` | **rejected**: error[E0506]: cannot assign to `ship` because it is borrowed --> 01-ship.rs:26:5 | Matcha accepted; Rust accepted |
| `ship.position` | `ship.position = Point { x = 9, y = 9 };` | **rejected**: rejected by R9 at line 22: 'ship.position' is used while the write reference 'pilot' into it is still in use | `ship.position = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ship.position` because it is borrowed --> 01-ship-position.rs:26:5 | Matcha accepted; Rust accepted |
| `ship.velocity` | `ship.velocity = Point { x = 9, y = 9 };` | **rejected**: rejected by R9 at line 22: 'ship.velocity' is used while the write reference 'pilot' into it is still in use | `ship.velocity = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ship.velocity` because it is borrowed --> 01-ship-velocity.rs:26:5 | Matcha accepted; Rust accepted |
| `beacon` | `beacon = Point { x = 9, y = 9 };` | accepted | `beacon = Point { x: 9, y: 9 };` | accepted | - |
| `cap` | `cap = 9;` | accepted | `cap = 9;` | accepted | - |

Result: Both languages agree. The Matcha arrow `-> body.*.velocity` names one field, but the argument is the reborrow `&pilot.*`, so `push` keeps `pilot` in use, and `pilot` is a write reference to all of `ship`. Rust behaves the same way through the implicit reborrow of `pilot`. `beacon` and `cap` do not flow into the result.


## 02

Topic: References stored in structures, read through a chain of references, and used again many lines later. Traps: 2, 4.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 29 | `home` |
| Rust | no | 32 | `home`, `shop`, `home_label`, `shop_label` |

### Matcha: `npm run check -- ../readability-test/reading-v2/02.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/02.mt

checker: rejected by R8 at line 29: 'home.y' is written while the read reference 'corner' into it is still in use
interpreter: shared-write at line 29: line 29: writes 'home.y' while the read reference to 'home' from line 14 is still used
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 02.rs`

```text
error[E0506]: cannot assign to `home.y` because it is borrowed
  --> 02.rs:32:5
   |
17 |     let home_label = Label { anchor: &home, size: 2 };
   |                                      ----- `home.y` is borrowed here
...
32 |     home.y = park.y + width;
   |     ^^^^^^^^^^^^^^^^^^^^^^^ `home.y` is assigned to here but it was already borrowed
33 |     let area = width + height;
34 |     println!("{}", corner.x + area);
   |                    -------- borrow later used here

warning: value assigned to `home` is never read
  --> 02.rs:32:5
   |
32 |     home.y = park.y + width;
   |     ^^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 18, Rust line 21), adds the write below, then uses the marked reference once: Matcha `val probeUse = corner.*.x;`, Rust `println!("{}", corner.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `home` | `home = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 19: 'home' is written while the read reference 'corner' into it is still in use | `home = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `home` because it is borrowed --> 02-home.rs:22:5 | Matcha accepted; Rust accepted |
| `shop` | `shop = Point { x = 9, y = 9 };` | accepted | `shop = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `shop` because it is borrowed --> 02-shop.rs:22:5 | Rust accepted |
| `park` | `park = Point { x = 9, y = 9 };` | accepted | `park = Point { x: 9, y: 9 };` | accepted | - |
| `homeLabel` | `homeLabel = Label { anchor = *park, size = 9 };` | accepted | `home_label = Label { anchor: &park, size: 9 };` | **rejected**: error[E0506]: cannot assign to `home_label` because it is borrowed --> 02-homeLabel.rs:22:5 | Rust accepted |
| `shopLabel` | `shopLabel = Label { anchor = *park, size = 9 };` | accepted | `shop_label = Label { anchor: &park, size: 9 };` | **rejected**: error[E0506]: cannot assign to `shop_label` because it is borrowed --> 02-shopLabel.rs:22:5 | Rust accepted |
| `layer` | `layer = Layer { top = *shopLabel, bottom = *shopLabel };` | accepted | `layer = Layer { top: &shop_label, bottom: &shop_label };` | accepted | - |

Result: **The languages disagree on question 3.** In Matcha, `corner` is a copy of the reference in `homeLabel.anchor`. A copy takes over the arrow of its source (R5), so `corner` points at `home` only. In Rust, `Layer<'a>` holds `&'a Label<'a>`, so the borrows of the labels and the references inside them share one lifetime. `corner` has type `&'a Point`, so it keeps the loans of `home_label`, `shop_label`, `home` and `shop` alive. `layer` is free in both languages, because `corner` does not depend on the borrow `view`.


## 03

Topic: Closures that capture by reference and are called again many lines later. Traps: 6, 4.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 26 | `scores`, `limit` |
| Rust | no | 27 | `scores`, `limit` |

### Matcha: `npm run check -- ../readability-test/reading-v2/03.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/03.mt

checker: rejected by R8 at line 26: 'bonus' is written while the read reference 'record.bonus' into it is still in use
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 03.rs`

```text
error[E0506]: cannot assign to `bonus` because it is borrowed
  --> 03.rs:27:5
   |
 6 |     let mut record = |value: i32| {
   |                      ------------ `bonus` is borrowed here
 7 |         if value > bonus {
   |                    ----- borrow occurs due to use in closure
...
27 |     bonus = round;
   |     ^^^^^^^^^^^^^ `bonus` is assigned to here but it was already borrowed
...
31 |     record(spare);
   |     ------ borrow later used here

warning: value assigned to `bonus` is never read
  --> 03.rs:27:5
   |
27 |     bonus = round;
   |     ^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 13, Rust line 14), adds the write below, then uses the marked reference once: Matcha `val probeUse = boost(1);`, Rust `println!("{}", boost(1));` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `scores` | `append(scores, 9);` | **rejected**: rejected by R8 at line 14: 'scores' is written while the read reference 'view' into it is still in use | `scores.push(9);` | **rejected**: error[E0502]: cannot borrow `scores` as mutable because it is also borrowed as immutable --> 03-scores.rs:15:5 | Matcha accepted; Rust accepted |
| `bonus` | `bonus = 9;` | accepted | `bonus = 9;` | accepted | - |
| `log` | `append(log, 9);` | accepted | `log.push(9);` | accepted | - |
| `limit` | `limit = 9;` | **rejected**: rejected by R8 at line 14: 'limit' is written while the read reference 'boost.limit' into it is still in use | `limit = 9;` | **rejected**: error[E0506]: cannot assign to `limit` because it is borrowed --> 03-limit.rs:15:5 | Matcha accepted; Rust accepted |

Result: Both languages agree. `boost` captures `best` and `limit`, and `best` points into `scores`. `bonus` and `log` belong to `record`, not to `boost`. The error is the write to `bonus`: `record` captures it and is called again at Matcha line 30 and Rust line 31.


## 04

Topic: A reference that may point at different places after a loop with a branch, stored next to a write reference in one structure. Traps: 5, 8.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `first`, `second`, `note` |
| Rust | yes | - | `first`, `second`, `third`, `note` |

### Matcha: `npm run check -- ../readability-test/reading-v2/04.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/04.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 04.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 17, Rust line 19), adds the write below, then uses the marked reference once: Matcha `val probeUse = cursor.hint.*.x;`, Rust `println!("{}", cursor.hint.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `first` | `first = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 18: 'first' is written while the read reference 'cursor.hint' into it is still in use | `first = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `first` because it is borrowed --> 04-first.rs:20:5 | Matcha accepted; Rust accepted |
| `second` | `second = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 18: 'second' is written while the read reference 'cursor.hint' into it is still in use | `second = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `second` because it is borrowed --> 04-second.rs:20:5 | Matcha accepted; Rust accepted |
| `third` | `third = Point { x = 9, y = 9 };` | accepted | `third = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `third` because it is borrowed --> 04-third.rs:20:5 | Rust accepted |
| `note` | `note = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 18: 'note' is written while the read reference 'cursor.hint' into it is still in use | `note = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `note` because it is borrowed --> 04-note.rs:20:5 | Matcha accepted; Rust accepted |
| `guide` | `guide = *second;` | accepted | `guide = &second;` | accepted | - |

Result: **The languages disagree on question 3.** `guide` keeps `first` if the loop runs zero times, and it may point at `second` or `note` after it. Matcha follows each field, so `cursor.hint` does not cover `third`. Rust's `Cursor<'a>` has one lifetime for both fields, so a use of `cursor.hint` keeps the `&mut third` loan of `cursor.focus` alive too.


## 05

Topic: A generic function whose `T` is a reference at the call, with a list of references in a structure. Traps: 7, 2.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `depot`, `market` |
| Rust | yes | - | `depot`, `market`, `harbor` |

### Matcha: `npm run check -- ../readability-test/reading-v2/05.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/05.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 05.rs`

```text
warning: value assigned to `market` is never read
  --> 05.rs:32:5
   |
32 |     market.y = offset;
   |     ^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

warning: 1 warning emitted

exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 22, Rust line 26), adds the write below, then uses the marked reference once: Matcha `val probeUse = start.*.x;`, Rust `println!("{}", start.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `depot` | `depot = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 23: 'depot' is written while the read reference 'start' into it is still in use | `depot = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `depot` because it is borrowed --> 05-depot.rs:27:5 | Matcha accepted; Rust accepted |
| `market` | `market = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 23: 'market' is written while the read reference 'start' into it is still in use | `market = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `market` because it is borrowed --> 05-market.rs:27:5 | Matcha accepted; Rust accepted |
| `harbor` | `harbor = Point { x = 9, y = 9 };` | accepted | `harbor = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `harbor` because it is borrowed --> 05-harbor.rs:27:5 | Rust accepted |
| `route` | `route = Route { stops = List(*depot), length = 1 };` | accepted | `route = Route { stops: vec![&depot], length: 1 };` | accepted | - |

Result: **The languages disagree on question 3.** Matcha resolves the arrow `-> values[_].*` at the call: `start` points where the list's references point at that moment, at `depot` or `market`. In Rust, `T` is `&'a Point` with the one lifetime of `Route<'a>`. The later `route.stops.push(&harbor)` puts the loan of `harbor` into the same lifetime, so `start` keeps `harbor` borrowed. Neither language keeps `route` borrowed, because `start` points past the list.


## 06

Topic: A generic function and a plain function with several reference parameters, where only one flows into the result. Traps: 7, 3.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 29 | `north`, `south`, `targets` |
| Rust | no | 33 | `north`, `south`, `targets` |

### Matcha: `npm run check -- ../readability-test/reading-v2/06.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/06.mt

checker: rejected by R8 at line 29: 'north.x' is written while the read reference 'targets._' into it is still in use
interpreter: shared-write at line 29: line 29: writes 'north.x' while the read reference to 'north' from line 22 is still used
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 06.rs`

```text
error[E0506]: cannot assign to `north.x` because it is borrowed
  --> 06.rs:33:5
   |
26 |     let targets = vec![&north, &south];
   |                        ------ `north.x` is borrowed here
...
33 |     north.x = zone.high.y;
   |     ^^^^^^^^^^^^^^^^^^^^^ `north.x` is assigned to here but it was already borrowed
34 |     let reach = chosen.y + scale;
   |                 -------- borrow later used here

warning: value assigned to `north` is never read
  --> 06.rs:33:5
   |
33 |     north.x = zone.high.y;
   |     ^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 24, Rust line 28), adds the write below, then uses the marked reference once: Matcha `val probeUse = chosen.*.*.x;`, Rust `println!("{}", chosen.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `north` | `north = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 25: 'north' is written while the read reference 'targets._' into it is still in use | `north = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `north` because it is borrowed --> 06-north.rs:29:5 | Matcha accepted; Rust accepted |
| `south` | `south = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 25: 'south' is written while the read reference 'targets._' into it is still in use | `south = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `south` because it is borrowed --> 06-south.rs:29:5 | Matcha accepted; Rust accepted |
| `zone` | `zone = Area { low = Point { x = 1, y = 1 }, high = Point { x = 2, y = 2 } };` | accepted | `zone = Area { low: Point { x: 1, y: 1 }, high: Point { x: 2, y: 2 } };` | accepted | - |
| `weights` | `append(weights, 9);` | accepted | `weights.push(9);` | accepted | - |
| `targets` | `append(targets, *south);` | **rejected**: rejected by R8 at line 25: 'targets' is written while the read reference 'chosen' into it is still in use | `targets.push(&south);` | **rejected**: error[E0502]: cannot borrow `targets` as mutable because it is also borrowed as immutable --> 06-targets.rs:29:5 | Matcha accepted; Rust accepted |
| `scale` | `scale = 9;` | accepted | `scale = 9;` | accepted | - |

Result: Both languages agree. `chosen` points into an element of `targets`, and that element points at `north` or `south`. `weights` does not flow into the result of `pick`, and `corner` returns into `zone` only, so `weights`, `scale` and `zone` can change. The error is the write to `north` while `chosen` is still used on the next line.


## 07

Topic: A structure with a write reference and a read reference, and reborrows of the write reference. Traps: 1, 8.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 25 | `cursor` |
| Rust | no | 29 | `cursor`, `ruler` |

### Matcha: `npm run check -- ../readability-test/reading-v2/07.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/07.mt

checker: rejected by R8 at line 25: 'ruler.y' is written while the read reference 'editor.guide' into it is still in use
interpreter: shared-write at line 25: line 25: writes 'ruler.y' while the read reference to 'ruler' from line 17 is still used
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 07.rs`

```text
error[E0506]: cannot assign to `ruler.y` because it is borrowed
  --> 07.rs:29:5
   |
21 |     let editor = Editor { target: &mut cursor, guide: &ruler };
   |                                                       ------ `ruler.y` is borrowed here
...
29 |     ruler.y = 5;
   |     ^^^^^^^^^^^ `ruler.y` is assigned to here but it was already borrowed
30 |     spare.y = editor.guide.y;
   |               -------------- borrow later used here

warning: value assigned to `spare` is never read
  --> 07.rs:30:5
   |
30 |     spare.y = editor.guide.y;
   |     ^^^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 19, Rust line 23), adds the write below, then uses the marked reference once: Matcha `val probeUse = tip.*;`, Rust `println!("{}", *tip);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `cursor` | `cursor = Point { x = 9, y = 9 };` | **rejected**: rejected by R9 at line 20: 'cursor' is used while the write reference 'editor.target' into it is still in use | `cursor = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `cursor` because it is borrowed --> 07-cursor.rs:24:5 | Matcha accepted; Rust accepted |
| `ruler` | `ruler = Point { x = 9, y = 9 };` | accepted | `ruler = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ruler` because it is borrowed --> 07-ruler.rs:24:5 | Rust accepted |
| `spare` | `spare = Point { x = 9, y = 9 };` | accepted | `spare = Point { x: 9, y: 9 };` | accepted | - |
| `step` | `step = 9;` | accepted | `step = 9;` | accepted | - |

Result: **The languages disagree on question 3.** `tip` comes from a reborrow of `editor.target`. Matcha follows that field only, so `tip` covers `cursor`. Rust's `Editor<'a>` has one lifetime for both fields. The reborrow of `*editor.target` needs `'a` to outlive `tip`, so the loan of `ruler` in `editor.guide` stays alive too. The error itself is the same in both: `editor.guide` is still used on the next line.


## 08

Topic: Closures that capture a reference that points at one of two places after a branch. Traps: 6, 5.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `low`, `high`, `bound` |
| Rust | yes | - | `low`, `high` |

### Matcha: `npm run check -- ../readability-test/reading-v2/08.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/08.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 08.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 15, Rust line 17), adds the write below, then uses the marked reference once: Matcha `val probeUse = clamp(1);`, Rust `println!("{}", clamp(1));` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `low` | `low = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 16: 'low' is written while the read reference 'bound' into it is still in use | `low = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `low` because it is borrowed --> 08-low.rs:18:5 | Matcha accepted; Rust accepted |
| `high` | `high = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 16: 'high' is written while the read reference 'bound' into it is still in use | `high = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `high` because it is borrowed --> 08-high.rs:18:5 | Matcha accepted; Rust accepted |
| `origin` | `origin = Point { x = 9, y = 9 };` | accepted | `origin = Point { x: 9, y: 9 };` | accepted | - |
| `total` | `total = 9;` | accepted | `total = 9;` | accepted | - |
| `bound` | `bound = *origin;` | **rejected**: rejected by R8 at line 16: 'bound' is written while the read reference 'clamp.bound' into it is still in use | `bound = &origin;` | accepted | Matcha accepted |

Result: **The languages disagree on question 3.** `bound` points at `low` or `high`, and `clamp` reads through it. A Matcha closure captures the name `bound` with `*` (R31), so a new value for `bound` is an error while `clamp` is in use. A Rust closure captures places (edition 2021 and later): `clamp` borrows the point behind `bound`, not the variable `bound`. So rustc accepts a new value for `bound`. `origin` and `total` are arguments or captures of other closures, not of `clamp`.


## 09

Topic: A reborrow of a write reference, with a result that is used again many lines later. Traps: 1, 4.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 27 | `depot` (both `depot.counts` and `depot.total`) |
| Rust | no | 30 | `depot` (both `depot.counts` and `depot.total`) |

### Matcha: `npm run check -- ../readability-test/reading-v2/09.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/09.mt

checker: rejected by R9 at line 27: 'keeper' is used while the write reference 'held' into it is still in use
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 09.rs`

```text
error[E0506]: cannot assign to `keeper.total` because it is borrowed
  --> 09.rs:30:5
   |
21 |     let held = reserve(keeper, 3); // MARK: held
   |                        ------ `keeper.total` is borrowed here
...
30 |     keeper.total = tally;
   |     ^^^^^^^^^^^^^^^^^^^^ `keeper.total` is assigned to here but it was already borrowed
31 |     if tally > 30 {
32 |         *held = tally;
   |         ------------- borrow later used here

error: aborting due to 1 previous error

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 18, Rust line 21), adds the write below, then uses the marked reference once: Matcha `val probeUse = held.*;`, Rust `println!("{}", *held);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `depot.counts` | `append(depot.counts, 9);` | **rejected**: rejected by R9 at line 19: 'depot.counts' is used while the write reference 'keeper' into it is still in use | `depot.counts.push(9);` | **rejected**: error[E0499]: cannot borrow `depot.counts` as mutable more than once at a time --> 09-depot-counts.rs:22:5 | Matcha accepted; Rust accepted |
| `depot.total` | `depot.total = 9;` | **rejected**: rejected by R9 at line 19: 'depot.total' is used while the write reference 'keeper' into it is still in use | `depot.total = 9;` | **rejected**: error[E0506]: cannot assign to `depot.total` because it is borrowed --> 09-depot-total.rs:22:5 | Matcha accepted; Rust accepted |
| `spare` | `spare = Stock { counts = List(9), total = 9 };` | accepted | `spare = Stock { counts: vec![9], total: 9 };` | accepted | - |

Result: Both languages agree. The Matcha arrow names `stock.*.counts`, but the argument is the reborrow `&keeper.*`, so `held` keeps `keeper` in use, and `keeper` covers all of `depot`. Rust reborrows `keeper` implicitly, with the same effect. The error is the write through `keeper` while `held` is still used at Matcha line 29 and Rust line 32.


## 10

Topic: References stored in structures and read through a chain, in a structure with a write reference field and a read reference field. Traps: 2, 8.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `mill` |
| Rust | yes | - | `dock`, `mill` |

### Matcha: `npm run check -- ../readability-test/reading-v2/10.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/10.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 10.rs`

```text
warning: value assigned to `dock` is never read
  --> 10.rs:32:5
   |
32 |     dock.y = path;
   |     ^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

warning: value assigned to `gate` is never read
  --> 10.rs:33:5
   |
33 |     gate.x = second.weight;
   |     ^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?

warning: 2 warnings emitted

exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 18, Rust line 21), adds the write below, then uses the marked reference once: Matcha `val probeUse = anchor.*.x;`, Rust `println!("{}", anchor.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `dock` | `dock = Point { x = 9, y = 9 };` | accepted | `dock = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `dock` because it is borrowed --> 10-dock.rs:22:5 | Rust accepted |
| `mill` | `mill = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 19: 'mill' is written while the read reference 'anchor' into it is still in use | `mill = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `mill` because it is borrowed --> 10-mill.rs:22:5 | Matcha accepted; Rust accepted |
| `gate` | `gate = Point { x = 9, y = 9 };` | accepted | `gate = Point { x: 9, y: 9 };` | accepted | - |
| `first` | `first = Pin { spot = *gate, weight = 9 };` | accepted | `first = Pin { spot: &gate, weight: 9 };` | accepted | - |
| `second` | `second = Pin { spot = *gate, weight = 9 };` | accepted | `second = Pin { spot: &gate, weight: 9 };` | accepted | - |

Result: **The languages disagree on question 3.** In Matcha, `anchor` is a copy of the reference in `second.spot`, so it points at `mill` only. Rust's `Board<'a, 'b>` keeps the borrows of the pins (`'a`) apart from the references inside them (`'b`), but both pins share `'b`. `anchor` has type `&'b Point`, so it keeps the loans of `dock` and `mill` alive. `first` and `second` are free in both languages. `gate` is borrowed only after the `// MARK` line.


## 11

Topic: A structure with a write reference field and a read reference field, where the read field changes on one path, and a use many lines later. Traps: 8, 5, 4.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 25 | `config`, `fallback` |
| Rust | no | 28 | `jobs`, `config`, `fallback` |

### Matcha: `npm run check -- ../readability-test/reading-v2/11.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/11.mt

checker: rejected by R8 at line 25: 'fallback.step' is written while the read reference 'batch.rules' into it is still in use
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 11.rs`

```text
error[E0506]: cannot assign to `fallback.step` because it is borrowed
  --> 11.rs:28:5
   |
18 |         batch.rules = &fallback;
   |                       --------- `fallback.step` is borrowed here
...
28 |     fallback.step = finished[0];
   |     ^^^^^^^^^^^^^^^^^^^^^^^^^^^ `fallback.step` is assigned to here but it was already borrowed
...
33 |     submit(&mut batch, count);
   |            ---------- borrow later used here

warning: value assigned to `config` is never read
  --> 11.rs:34:5
   |
34 |     config.limit = count;
   |     ^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 18, Rust line 21), adds the write below, then uses the marked reference once: Matcha `val probeUse = batch.rules.*.limit;`, Rust `println!("{}", batch.rules.limit);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `jobs` | `append(jobs, 9);` | accepted | `jobs.push(9);` | **rejected**: error[E0499]: cannot borrow `jobs` as mutable more than once at a time --> 11-jobs.rs:22:5 | Rust accepted |
| `done` | `append(done, 9);` | accepted | `done.push(9);` | accepted | - |
| `config` | `config = Settings { limit = 9, step = 9 };` | **rejected**: rejected by R8 at line 19: 'config' is written while the read reference 'batch.rules' into it is still in use | `config = Settings { limit: 9, step: 9 };` | **rejected**: error[E0506]: cannot assign to `config` because it is borrowed --> 11-config.rs:22:5 | Matcha accepted; Rust accepted |
| `fallback` | `fallback = Settings { limit = 9, step = 9 };` | **rejected**: rejected by R8 at line 19: 'fallback' is written while the read reference 'batch.rules' into it is still in use | `fallback = Settings { limit: 9, step: 9 };` | **rejected**: error[E0506]: cannot assign to `fallback` because it is borrowed --> 11-fallback.rs:22:5 | Matcha accepted; Rust accepted |

Result: **The languages disagree on question 3.** `batch.rules` points at `config` or, on one path, at `fallback`. Matcha follows the field `rules` alone. Rust's `Batch<'a>` has one lifetime for both fields, so a use of `batch.rules` keeps the `&mut jobs` loan of `batch.queue` alive too. The error is the write to `fallback` while `batch` is still used at Matcha line 30 and Rust line 33.


## 12

Topic: A function with two lifetimes, where only one argument flows into the result, called in a loop with a branch. Traps: 3, 5.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `road`, `rail` |
| Rust | yes | - | `road`, `rail` |

### Matcha: `npm run check -- ../readability-test/reading-v2/12.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading-v2/12.mt

checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type lib --emit=metadata -A dead_code -o <scratchpad>/out.rmeta 12.rs`

```text
warning: value assigned to `rail` is never read
  --> 12.rs:37:5
   |
37 |     rail.from.x = road.to.x;
   |     ^^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

warning: 1 warning emitted

exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 27, Rust line 31), adds the write below, then uses the marked reference once: Matcha `val probeUse = focus.*.x;`, Rust `println!("{}", focus.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `road` | `road = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };` | **rejected**: rejected by R8 at line 28: 'road' is written while the read reference 'focus' into it is still in use | `road = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };` | **rejected**: error[E0506]: cannot assign to `road` because it is borrowed --> 12-road.rs:32:5 | Matcha accepted; Rust accepted |
| `road.from` | `road.from = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 28: 'road.from' is written while the read reference 'focus' into it is still in use | `road.from = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `road.from` because it is borrowed --> 12-road-from.rs:32:5 | Matcha accepted; Rust accepted |
| `road.to` | `road.to = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 28: 'road.to' is written while the read reference 'focus' into it is still in use | `road.to = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `road.to` because it is borrowed --> 12-road-to.rs:32:5 | Matcha accepted; Rust accepted |
| `rail` | `rail = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };` | **rejected**: rejected by R8 at line 28: 'rail' is written while the read reference 'focus' into it is still in use | `rail = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };` | **rejected**: error[E0506]: cannot assign to `rail` because it is borrowed --> 12-rail.rs:32:5 | Matcha accepted; Rust accepted |
| `frame` | `frame = Segment { from = Point { x = 1, y = 1 }, to = Point { x = 2, y = 2 } };` | accepted | `frame = Segment { from: Point { x: 1, y: 1 }, to: Point { x: 2, y: 2 } };` | accepted | - |

Result: Both languages agree. After the loop, `focus` points into `road` (no iteration, or the `else` path) or into `rail`. `frame` is the window argument, which does not flow into the result. After the `// MARK` line, `focus` gets a new value that points into `rail` only, so the later writes to `road` are fine.

## Update after slices 14 and 15 of the prototype (2026-12-20)

The prototype changed twice after round 2. Slice 14: a call's result keeps in use only what its arrows name, so a reborrow such as `&keeper.*` ends with the call. Slice 15: closures capture places, not whole names. The Matcha key changes in two pairs. The Rust key does not change. `probes/results.json` holds the new probe results.

| Pair | Question | Before | After |
|---|---|---|---|
| 09 | 1. Accepted? | no | **yes** (`keeper.*.total = tally;` is now allowed while `held` is used) |
| 09 | 2. First error line | 27 | **-** |
| 08 | 3. Places | `low`, `high`, `bound` | **`low`, `high`** (the closure now captures the place behind `bound`, not the name) |

So pair 09 now has different verdicts: Matcha accepts it, Rust rejects it on line 30.

Question 3 of pair 09 stays `depot` (both fields) in Matcha. A direct write to `depot.total` still conflicts, but with `keeper`, which is used later. A write through `keeper` (line 27) no longer conflicts with `held`.

