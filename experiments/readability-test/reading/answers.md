# Answer key

Readers never see this file.

## How the key was made

1. Questions 1 and 2 come from the tools. Matcha: `npm run check -- <file>`, run in `experiments/reference-checker`. Only the `checker:` line counts. The `interpreter:` line runs one path, with every `?` false, and is shown because the command prints it. Rust: `rustc 1.96.0` with `--edition 2024 --crate-type bin --emit=metadata`. The line `exit code: N` is added by the shell.
2. Question 3 comes from probes, not from opinion. For each candidate place, a copy of the program ends at the `// MARK` line, writes the place, and then uses the marked reference once. A rejection means that the marked reference can point into the place.
3. Each rejected probe has a control: the same copy without the later use. Every control is accepted. So each rejection comes from the marked reference, not from something else in the program.
4. For a program with an error, the probe copy ends before the error line, because every `// MARK` line comes before the first error.
5. A whole-variable write overlaps every field. So when only a field conflicts, the key names the field, and the probe of the whole variable is rejected too.
6. The probe files were built in the session scratchpad. Each section below gives the exact write and use lines, so anyone can rebuild a probe.

## Scoring

1. Question 1 is correct if the answer matches the tool.
2. Question 2 is correct if the line number matches. For an accepted program, the correct answer is `-`.
3. Question 3 is correct if the set of places is exactly the key's set for the reader's language. Score a whole variable as equal to the list of all its fields. Record partial answers too: places missing and places too many.

## Summary

| Program | Topic | Verdict | First error: Matcha / Rust | Question 3: Matcha | Question 3: Rust | Question 3 agrees? |
|---|---|---|---|---|---|---|
| 01 | A function that returns a reference into one of two arguments | accepted | - | `shop`, `park` | `shop`, `park` | yes |
| 02 | A function that returns a reference into one of two arguments | one error | line 12 / line 12 | `road.end`, `origin` | `road` (both `road.start` and `road.end`), `origin` | **no** |
| 03 | A structure that holds references, filled from a list, then the list changes | one error | line 13 / line 12 | `stops` | `stops`, `origin` | **no** |
| 04 | A structure that holds references, filled from a list, then the list changes | accepted | - | `samples` | `samples` | yes |
| 05 | Writing through a field reference while another field is borrowed | accepted | - | `ball.velocity` | `ball` (both `ball.position` and `ball.velocity`) | **no** |
| 06 | Writing through a field reference while another field is borrowed | one error | line 11 / line 13 | `ball.velocity`, `puck.velocity` | `ball.velocity`, `puck.velocity`, `puck.position` | **no** |
| 07 | A function that stores a reference into a `&` parameter | one error | line 15 / line 18 | `left`, `middle`, `right` | `left`, `middle`, `right` | yes |
| 08 | A function that stores a reference into a `&` parameter | accepted | - | `home`, `office` | `home`, `office` | yes |
| 09 | Arenas | accepted | - | `pool` (a new cell of the arena) | `pool` (a new cell of the arena) | yes |
| 10 | Arenas | one error | line 11 / line 21 | `pool`, `home`, `shop` | `pool`, `shop` | **no** |
| 11 | Unions with `match` | one error | line 18 / line 17 | `home`, `park` | `home`, `park` | yes |
| 12 | Unions with `match` | accepted | - | `sensor`, `minimum` | `sensor`, `minimum` | yes |

Six pairs are accepted and six have one error. Every pair has the same verdict in both languages, and the error is on the same statement.

Question 3 disagrees in five pairs:

1. Fields across a function (02): a Matcha arrow can name one field, as in `-> line.*.end`. A Rust lifetime covers the whole argument.
2. One lifetime for a structure (03, 05, 06): idiomatic Rust gives a structure of references one lifetime. Then a use of one field keeps the loans of every field alive. Matcha arrows follow each field.
3. Stored references in an arena (10): the Matcha checker merges all references that callees store into one arena. Rust keeps them apart, because each call has its own lifetime. Here Matcha is the stricter tool.


## 01

Topic: A function that returns a reference into one of two arguments.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `shop`, `park` |
| Rust | yes | - | `shop`, `park` |

### Matcha: `npm run check -- ../readability-test/reading/01.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/01.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 01.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 11, Rust line 12), adds the write below, then uses the marked reference once: Matcha `val probeUse = nearest.*.x;`, Rust `println!("{}", nearest.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `home` | `home = Point { x = 9, y = 9 };` | accepted | `home = Point { x: 9, y: 9 };` | accepted | - |
| `shop` | `shop = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 12: 'shop' is written while the read reference 'nearest' into it is still in use | `shop = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `shop` because it is borrowed --> 01-shop.rs:13:5 | Matcha accepted; Rust accepted |
| `park` | `park = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 12: 'park' is written while the read reference 'nearest' into it is still in use | `park = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `park` because it is borrowed --> 01-park.rs:13:5 | Matcha accepted; Rust accepted |

Result: Both languages agree. The parameter `target` has no arrow in Matcha and no `'a` in Rust, so the result does not point into `home`, and `home` can change.


## 02

Topic: A function that returns a reference into one of two arguments.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 12 | `road.end`, `origin` |
| Rust | no | 12 | `road` (both `road.start` and `road.end`), `origin` |

### Matcha: `npm run check -- ../readability-test/reading/02.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/02.mt
checker: rejected by R8 at line 12: 'origin.x' is written while the read reference 'target' into it is still in use
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 02.rs`

```text
error[E0506]: cannot assign to `origin.x` because it is borrowed
  --> 02.rs:12:5
   |
11 |     let target = end_or(&road, &origin); // MARK: target
   |                                ------- `origin.x` is borrowed here
12 |     origin.x = 1;
   |     ^^^^^^^^^^^^ `origin.x` is assigned to here but it was already borrowed
13 |     println!("{}", target.x);
   |                    -------- borrow later used here

warning: value assigned to `origin` is never read
  --> 02.rs:12:5
   |
12 |     origin.x = 1;
   |     ^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 11, Rust line 11), adds the write below, then uses the marked reference once: Matcha `val probeUse = target.*.x;`, Rust `println!("{}", target.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `road` | `road = Line { start = Point { x = 1, y = 1 }, end = Point { x = 2, y = 2 } };` | **rejected**: rejected by R8 at line 12: 'road' is written while the read reference 'target' into it is still in use | `road = Line { start: Point { x: 1, y: 1 }, end: Point { x: 2, y: 2 } };` | **rejected**: error[E0506]: cannot assign to `road` because it is borrowed --> 02-road.rs:12:5 | Matcha accepted; Rust accepted |
| `road.start` | `road.start = Point { x = 9, y = 9 };` | accepted | `road.start = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `road.start` because it is borrowed --> 02-road-start.rs:12:5 | Rust accepted |
| `road.end` | `road.end = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 12: 'road.end' is written while the read reference 'target' into it is still in use | `road.end = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `road.end` because it is borrowed --> 02-road-end.rs:12:5 | Matcha accepted; Rust accepted |
| `origin` | `origin = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 12: 'origin' is written while the read reference 'target' into it is still in use | `origin = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `origin` because it is borrowed --> 02-origin.rs:12:5 | Matcha accepted; Rust accepted |

Result: **The languages disagree on question 3.** The Matcha arrow `-> line.*.end` names one field, so a write to `road.start` is accepted. The Rust lifetime `'a` on `line: &'a Line` covers the whole `road`, so rustc rejects a write to `road.start` too.


## 03

Topic: A structure that holds references, filled from a list, then the list changes.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 13 | `stops` |
| Rust | no | 12 | `stops`, `origin` |

### Matcha: `npm run check -- ../readability-test/reading/03.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/03.mt
checker: rejected by R8 at line 13: 'stops' is written while the read reference 'bounds.first' into it is still in use
interpreter: use-after-free at line 14: line 14: follows a reference to 'buffer 1 from line 10[0]', which was freed when 'stops' grew on line 13
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 03.rs`

```text
error[E0502]: cannot borrow `stops` as mutable because it is also borrowed as immutable
  --> 03.rs:12:5
   |
11 |     let bounds = ends_of(&stops, &origin); // MARK: bounds.first
   |                          ------ immutable borrow occurs here
12 |     stops.push(Point { x: 3, y: 3 });
   |     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ mutable borrow occurs here
13 |     println!("{}", bounds.first.x);
   |                    -------------- immutable borrow later used here

error: aborting due to 1 previous error

For more information about this error, try `rustc --explain E0502`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 12, Rust line 11), adds the write below, then uses the marked reference once: Matcha `val probeUse = bounds.first.*.x;`, Rust `println!("{}", bounds.first.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `stops` | `append(stops, Point { x = 9, y = 9 });` | **rejected**: rejected by R8 at line 13: 'stops' is written while the read reference 'bounds.first' into it is still in use | `stops.push(Point { x: 9, y: 9 });` | **rejected**: error[E0502]: cannot borrow `stops` as mutable because it is also borrowed as immutable --> 03-stops.rs:12:5 | Matcha accepted; Rust accepted |
| `origin` | `origin = Point { x = 9, y = 9 };` | accepted | `origin = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `origin` because it is borrowed --> 03-origin.rs:12:5 | Rust accepted |

Result: **The languages disagree on question 3.** Matcha gives each field of `Ends` its own arrows: `first -> points[_]` only. Rust's `Ends<'a>` has one lifetime for both fields, and `fallback: &'a Point` joins it, so `bounds.first` also keeps `origin` borrowed. Two lifetimes (`Ends<'a, 'b>`) would make Rust as precise, but one lifetime is the idiomatic choice.


## 04

Topic: A structure that holds references, filled from a list, then the list changes.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `samples` |
| Rust | yes | - | `samples` |

### Matcha: `npm run check -- ../readability-test/reading/04.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/04.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 04.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 17, Rust line 16), adds the write below, then uses the marked reference once: Matcha `val probeUse = range.highest.*.x;`, Rust `println!("{}", range.highest.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `samples` | `append(samples, Point { x = 9, y = 9 });` | **rejected**: rejected by R8 at line 18: 'samples' is written while the read reference 'view' into it is still in use | `samples.push(Point { x: 9, y: 9 });` | **rejected**: error[E0502]: cannot borrow `samples` as mutable because it is also borrowed as immutable --> 04-samples.rs:17:5 | Matcha accepted; Rust accepted |
| `archive` | `append(archive, Point { x = 9, y = 9 });` | accepted | `archive.push(Point { x: 9, y: 9 });` | accepted | - |

Result: Both languages agree. The Matcha message for the `samples` probe names `view`, the slice that `range.highest` was copied from. The control shows that the probe is rejected only because `range.highest` is used later.


## 05

Topic: Writing through a field reference while another field is borrowed.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `ball.velocity` |
| Rust | yes | - | `ball` (both `ball.position` and `ball.velocity`) |

### Matcha: `npm run check -- ../readability-test/reading/05.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/05.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 05.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 9, Rust line 12), adds the write below, then uses the marked reference once: Matcha `val probeUse = mover.step.*.x;`, Rust `println!("{}", mover.step.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `ball` | `ball = Body { position = Point { x = 1, y = 1 }, velocity = Point { x = 1, y = 1 } };` | **rejected**: rejected by R8 at line 10: 'ball' is written while the read reference 'mover.step' into it is still in use | `ball = Body { position: Point { x: 1, y: 1 }, velocity: Point { x: 1, y: 1 } };` | **rejected**: error[E0506]: cannot assign to `ball` because it is borrowed --> 05-ball.rs:13:5 | Matcha accepted; Rust accepted |
| `ball.position` | `ball.position = Point { x = 9, y = 9 };` | accepted | `ball.position = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ball.position` because it is borrowed --> 05-ball-position.rs:13:5 | Rust accepted |
| `ball.velocity` | `ball.velocity = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 10: 'ball.velocity' is written while the read reference 'mover.step' into it is still in use | `ball.velocity = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ball.velocity` because it is borrowed --> 05-ball-velocity.rs:13:5 | Matcha accepted; Rust accepted |

Result: **The languages disagree on question 3.** In Matcha, a use of `mover.step` keeps only `ball.velocity` borrowed. In Rust, `Mover<'a>` has one lifetime for `target` and `step`, so any use of `mover` keeps the `&mut ball.position` loan alive too. A write to the whole `ball` is rejected in both.


## 06

Topic: Writing through a field reference while another field is borrowed.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 11 | `ball.velocity`, `puck.velocity` |
| Rust | no | 13 | `ball.velocity`, `puck.velocity`, `puck.position` |

### Matcha: `npm run check -- ../readability-test/reading/06.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/06.mt
checker: rejected by R8 at line 11: 'ball.velocity.y' is written while the read reference 'mover.step' into it is still in use
interpreter: shared-write at line 11: line 11: writes 'ball.velocity.y' while the read reference to 'ball.velocity' from line 6 is still used
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 06.rs`

```text
error[E0506]: cannot assign to `ball.velocity.y` because it is borrowed
  --> 06.rs:13:5
   |
 8 |     let mut mover = Mover { target: &mut puck.position, step: &ball.velocity };
   |                                                               -------------- `ball.velocity.y` is borrowed here
...
13 |     ball.velocity.y = 0;
   |     ^^^^^^^^^^^^^^^^^^^ `ball.velocity.y` is assigned to here but it was already borrowed
14 |     mover.target.y += mover.step.y;
   |                       ------------ borrow later used here

warning: value assigned to `ball` is never read
  --> 06.rs:13:5
   |
13 |     ball.velocity.y = 0;
   |     ^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 10, Rust line 12), adds the write below, then uses the marked reference once: Matcha `val probeUse = mover.step.*.x;`, Rust `println!("{}", mover.step.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `ball.position` | `ball.position = Point { x = 9, y = 9 };` | accepted | `ball.position = Point { x: 9, y: 9 };` | accepted | - |
| `ball.velocity` | `ball.velocity = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 11: 'ball.velocity' is written while the read reference 'mover.step' into it is still in use | `ball.velocity = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `ball.velocity` because it is borrowed --> 06-ball-velocity.rs:13:5 | Matcha accepted; Rust accepted |
| `puck.position` | `puck.position = Point { x = 9, y = 9 };` | accepted | `puck.position = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `puck.position` because it is borrowed --> 06-puck-position.rs:13:5 | Rust accepted |
| `puck.velocity` | `puck.velocity = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 11: 'puck.velocity' is written while the read reference 'mover.step' into it is still in use | `puck.velocity = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `puck.velocity` because it is borrowed --> 06-puck-velocity.rs:13:5 | Matcha accepted; Rust accepted |

Result: **The languages disagree on question 3.** The reason is the same as in 05: Rust's single lifetime in `Mover<'a>` ties `step` to the `&mut puck.position` loan of `target`. In Matcha, a use of `mover.step` keeps only the targets of `step` borrowed.


## 07

Topic: A function that stores a reference into a `&` parameter.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 15 | `left`, `middle`, `right` |
| Rust | no | 18 | `left`, `middle`, `right` |

### Matcha: `npm run check -- ../readability-test/reading/07.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/07.mt
checker: rejected by R8 at line 15: 'middle.y' is written while the read reference 'picked' into it is still in use
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 07.rs`

```text
error[E0506]: cannot assign to `middle.y` because it is borrowed
  --> 07.rs:18:5
   |
15 |     select_if_higher(&mut chosen, &middle);
   |                                   ------- `middle.y` is borrowed here
...
18 |     middle.y = 0;
   |     ^^^^^^^^^^^^ `middle.y` is assigned to here but it was already borrowed
19 |     println!("{}", picked.y);
   |                    -------- borrow later used here

warning: value assigned to `middle` is never read
  --> 07.rs:18:5
   |
18 |     middle.y = 0;
   |     ^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 14, Rust line 17), adds the write below, then uses the marked reference once: Matcha `val probeUse = picked.*.y;`, Rust `println!("{}", picked.y);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `left` | `left = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 15: 'left' is written while the read reference 'picked' into it is still in use | `left = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `left` because it is borrowed --> 07-left.rs:18:5 | Matcha accepted; Rust accepted |
| `middle` | `middle = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 15: 'middle' is written while the read reference 'picked' into it is still in use | `middle = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `middle` because it is borrowed --> 07-middle.rs:18:5 | Matcha accepted; Rust accepted |
| `right` | `right = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 15: 'right' is written while the read reference 'picked' into it is still in use | `right = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `right` because it is borrowed --> 07-right.rs:18:5 | Matcha accepted; Rust accepted |
| `chosen` | `chosen = Selection { target = *left };` | accepted | `chosen = Selection { target: &left };` | accepted | - |

Result: Both languages agree. `picked` is a copy of `chosen.target`, so it does not point into `chosen`, and a new value for `chosen` is accepted.


## 08

Topic: A function that stores a reference into a `&` parameter.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `home`, `office` |
| Rust | yes | - | `home`, `office` |

### Matcha: `npm run check -- ../readability-test/reading/08.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/08.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 08.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 14, Rust line 16), adds the write below, then uses the marked reference once: Matcha `val probeUse = newest.*.x;`, Rust `println!("{}", newest.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `home` | `home = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 15: 'home' is written while the read reference 'newest' into it is still in use | `home = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `home` because it is borrowed --> 08-home.rs:17:5 | Matcha accepted; Rust accepted |
| `office` | `office = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 15: 'office' is written while the read reference 'newest' into it is still in use | `office = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `office` because it is borrowed --> 08-office.rs:17:5 | Matcha accepted; Rust accepted |
| `cafe` | `cafe = Point { x = 9, y = 9 };` | accepted | `cafe = Point { x: 9, y: 9 };` | accepted | - |
| `visited` | `append(visited, *home);` | accepted | `visited.push(&home);` | accepted | - |

Result: Both languages agree. `cafe` is passed as `limit` without an arrow or lifetime, so it is not stored. `newest` is a copy of an element, so it does not point into `visited`. Neither tool tells list elements apart, so `newest` may point at `home` or `office` although index 1 holds `office` at run time.


## 09

Topic: Arenas.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `pool` (a new cell of the arena) |
| Rust | yes | - | `pool` (a new cell of the arena) |

### Matcha: `npm run check -- ../readability-test/reading/09.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/09.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 09.rs`

```text
exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 12, Rust line 20), adds the write below, then uses the marked reference once: Matcha `val probeUse = middle.*.x;`, Rust `println!("{}", middle.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `start` | `start = Point { x = 9, y = 9 };` | accepted | `start = Point { x: 9, y: 9 };` | accepted | - |
| `end.*` (the cell from the first `createMutable` / `alloc`) | `end.* = Point { x = 9, y = 9 };` | accepted | `*end = Point { x: 9, y: 9 };` | accepted | - |
| `path` | `path = Segment { from = *start, to = *start };` | accepted | `path = Segment { from: &start, to: &start };` | accepted | - |
| `pool` | `pool = Arena();` | **rejected**: rejected by R9 at line 13: 'pool' is used while the write reference 'middle' into it is still in use | `pool = Arena { cells: RefCell::new(Vec::new()) };` | **rejected**: error[E0506]: cannot assign to `pool` because it is borrowed --> 09-pool.rs:21:5 | Matcha accepted; Rust accepted |

Result: Both languages agree. The Matcha arrow `-> new arena.*` gives a new cell that overlaps no other cell. In Rust, every `alloc` result borrows `pool` only, so `end`, `start` and `path` stay free.


## 10

Topic: Arenas.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 11 | `pool`, `home`, `shop` |
| Rust | no | 21 | `pool`, `shop` |

### Matcha: `npm run check -- ../readability-test/reading/10.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/10.mt
checker: rejected by R9 at line 11: 'shop.x' is used while the write reference 'pool.#refs' into it is still in use
interpreter: shared-write at line 11: line 11: writes 'shop.x' while the read reference to 'shop' from line 10 is still used
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 10.rs`

```text
error[E0506]: cannot assign to `shop.x` because it is borrowed
  --> 10.rs:21:5
   |
20 |     let second = attach(&pool, &shop, 2); // MARK: second
   |                                ----- `shop.x` is borrowed here
21 |     shop.x = 1;
   |     ^^^^^^^^^^ `shop.x` is assigned to here but it was already borrowed
22 |     println!("{}", second.anchor.x + second.size);
   |                    --------------- borrow later used here

warning: value assigned to `shop` is never read
  --> 10.rs:21:5
   |
21 |     shop.x = 1;
   |     ^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

error: aborting due to 1 previous error; 1 warning emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 10, Rust line 20), adds the write below, then uses the marked reference once: Matcha `val probeUse = second.*.anchor.*.x + second.*.size;`, Rust `println!("{}", second.anchor.x + second.size);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `home` | `home = Point { x = 9, y = 9 };` | **rejected**: rejected by R9 at line 11: 'home' is used while the write reference 'pool.#refs' into it is still in use | `home = Point { x: 9, y: 9 };` | accepted | Matcha accepted |
| `shop` | `shop = Point { x = 9, y = 9 };` | **rejected**: rejected by R9 at line 11: 'shop' is used while the write reference 'pool.#refs' into it is still in use | `shop = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `shop` because it is borrowed --> 10-shop.rs:21:5 | Matcha accepted; Rust accepted |
| `pool` | `pool = Arena();` | **rejected**: rejected by R8 at line 11: 'pool' is written while the read reference 'second' into it is still in use | `pool = Arena { cells: RefCell::new(Vec::new()) };` | **rejected**: error[E0506]: cannot assign to `pool` because it is borrowed --> 10-pool.rs:21:5 | Matcha accepted; Rust accepted |

Result: **The languages disagree on question 3, and here Matcha is the stricter one.** The Matcha checker keeps all references that callees stored into an arena in one hidden holder, `pool.#refs` (slice 10, decision 3). So `second` also reaches `home`, which the first call stored. In Rust, each call of `attach` gets its own `'a`, and `Arena` has no lifetime parameter, so `second` keeps only `shop` and `pool` borrowed.


## 11

Topic: Unions with `match`.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | no | 18 | `home`, `park` |
| Rust | no | 17 | `home`, `park` |

### Matcha: `npm run check -- ../readability-test/reading/11.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/11.mt
checker: rejected by R8 at line 18: 'home.x' is written while the read reference 'anchor' into it is still in use
interpreter: shared-write at line 18: line 18: writes 'home.x' while the read reference to 'home' from line 15 is still used
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 11.rs`

```text
error[E0506]: cannot assign to `home.x` because it is borrowed
  --> 11.rs:17:5
   |
14 |     let mut marker = Shape::Spot(&home);
   |                                  ----- `home.x` is borrowed here
...
17 |     home.x = 5;
   |     ^^^^^^^^^^ `home.x` is assigned to here but it was already borrowed
18 |     println!("{}", anchor.x);
   |                    -------- borrow later used here

warning: value assigned to `home` is never read
  --> 11.rs:17:5
   |
17 |     home.x = 5;
   |     ^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

warning: value assigned to `marker` is never read
  --> 11.rs:16:5
   |
16 |     marker = Shape::Circle(3);
   |     ^^^^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?

error: aborting due to 1 previous error; 2 warnings emitted

For more information about this error, try `rustc --explain E0506`.
exit code: 1
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 16, Rust line 15), adds the write below, then uses the marked reference once: Matcha `val probeUse = anchor.*.x;`, Rust `println!("{}", anchor.x);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `home` | `home = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 17: 'home' is written while the read reference 'anchor' into it is still in use | `home = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `home` because it is borrowed --> 11-home.rs:16:5 | Matcha accepted; Rust accepted |
| `park` | `park = Point { x = 9, y = 9 };` | **rejected**: rejected by R8 at line 17: 'park' is written while the read reference 'anchor' into it is still in use | `park = Point { x: 9, y: 9 };` | **rejected**: error[E0506]: cannot assign to `park` because it is borrowed --> 11-park.rs:16:5 | Matcha accepted; Rust accepted |
| `marker` | `marker = Shape.Circle(9);` | accepted | `marker = Shape::Circle(9);` | accepted | - |

Result: Both languages agree. The arrow `-> shape.*.Spot.*` and the lifetime `Shape<'a>` both say: the result points where the payload points, not into the union. So `marker` can change.


## 12

Topic: Unions with `match`.

| Language | 1. Accepted? | 2. First error line | 3. Places |
|---|---|---|---|
| Matcha | yes | - | `sensor`, `minimum` |
| Rust | yes | - | `sensor`, `minimum` |

### Matcha: `npm run check -- ../readability-test/reading/12.mt`

```text
> check
> node scripts/check.ts ../readability-test/reading/12.mt
checker: accepted
interpreter: no violation
```

### Rust: `rustc --edition 2024 --crate-type bin --emit=metadata -o <scratchpad>/out.rmeta 12.rs`

```text
warning: value assigned to `sensor` is never read
  --> 12.rs:18:5
   |
18 |     sensor = Reading::Exact(shown + backup);
   |     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
   |
   = help: maybe it is overwritten before being read?
   = note: `#[warn(unused_assignments)]` (part of `#[warn(unused)]`) on by default

warning: field `y` is never read
 --> 12.rs:1:24
  |
1 | struct Point { x: i32, y: i32 }
  |        -----           ^
  |        |
  |        field in this struct
  |
  = note: `#[warn(dead_code)]` (part of `#[warn(unused)]`) on by default

warning: 2 warnings emitted

exit code: 0
```

### Probes for question 3

Each probe copies the program up to and including the `// MARK` line (Matcha line 20, Rust line 15), adds the write below, then uses the marked reference once: Matcha `val probeUse = low.*;`, Rust `println!("{}", *low);` and the closing `}`. A `val` or `let` of the written name becomes `var` or `let mut`. A control copy without the later use must be accepted.

| Place | Matcha write | Matcha result | Rust write | Rust result | Controls |
|---|---|---|---|---|---|
| `sensor` | `sensor = Reading.Exact(9);` | **rejected**: rejected by R8 at line 21: 'sensor' is written while the read reference 'low' into it is still in use | `sensor = Reading::Exact(9);` | **rejected**: error[E0506]: cannot assign to `sensor` because it is borrowed --> 12-sensor.rs:16:5 | Matcha accepted; Rust accepted |
| `minimum` | `minimum = 9;` | **rejected**: rejected by R8 at line 21: 'minimum' is written while the read reference 'low' into it is still in use | `minimum = 9;` | **rejected**: error[E0506]: cannot assign to `minimum` because it is borrowed --> 12-minimum.rs:16:5 | Matcha accepted; Rust accepted |
| `backup` | `backup = 9;` | accepted | `backup = 9;` | accepted | - |

Result: Both languages agree. `backup` is not an argument of the call.
