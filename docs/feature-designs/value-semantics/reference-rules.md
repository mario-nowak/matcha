# Reference rules

Date: 2026-12-21.

## 1. Purpose and status

This document states Matcha's reference rules as they apply now. It is written for two readers: a human who wants to understand the model, and the agents that build the checker of the real compiler.

1. **This document** describes only the current version of each rule. It does not tell how a rule came about.
2. **`experiments/reference-checker/RULES.md`** stays as the history. It lists the rules R1 to R55 slice by slice, with every replaced version. Each rule here gives the old R numbers it comes from, in brackets.
3. **`experiments/reference-checker/FINDINGS.md`** tells why rules changed.
4. **The prototype checker** (`experiments/reference-checker/src/checker.ts` and `src/types.ts`) is the implementation that runs. Where this document and the code disagree, the code decides what "applies now" means, and the disagreement is a bug in this document.
5. **The fuzzer** is the evidence. Each slice ended with 1,000,000 generated programs, checked by the checker and run by an independent interpreter, without a hole.
6. **This document is not a formal proof.** Some rules have a soundness argument in RULES.md. None has a proof.

### The syntax of the examples

The examples use the prototype's syntax. It differs a little from the draft in `learning-matcha-systems-draft2.mt`:

1. A function is declared with `item name(...): Type = { ... };`, and its body ends with `return`. The draft also allows expression bodies.
2. `?` is an unknown condition, as in `if ? { }` and `while ? { }`. Values never matter to the reference rules, so the checker treats every path as possible.
3. `explicit frees;` as the first line turns on explicit mode. Without it, memory is freed automatically. Files must be closed in both modes.
4. Library calls are written as functions: `items(l)`, `mutableItems(l)`, `append(l, v)`, `create(a, v)`, `createMutable(a, v)`, `replace(&p, v)`, `open()`, `close(f)`, `size(f)`, `free(x)`, `drain(l)`.
5. `!` marks a function that can fail. It names no error type.
6. Every name must be unique in the whole program, also across functions and parameters.
7. There is no `+=`, no `.{ }` literal and no allocator.

Each example starts with a comment that states the verdict of the prototype:

- `// Accepted.` means the checker accepts the program.
- `// Rejected on line 6: LK1 (checker R8).` means the checker rejects the program on line 6. LK1 is the rule in this document. R8 is the rule name that the prototype reports.
- `(checker type R18)` means a type rule. The prototype reports it with the rule `type`, and its message starts with `R18:`.

Line numbers count from the comment line, which is line 1. Every example was checked with `npm run check -- <file>` in `experiments/reference-checker`.

## 2. Concepts

Each concept is defined once here. The rules use these words with exactly this meaning.

### Place

A place is a piece of memory that holds one value. A local, a field of a local, the value in a box and the elements of a list are places.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
var origin = Point { x = 0, y = 0 };
origin.y = 4;
```

`origin` is a place. `origin.y` is a place inside it.

### Path

A path is the name of a place. It starts at a name and adds one segment per step:

| Segment | Step | Source code |
|---|---|---|
| `x` | a field | `point.x` |
| `*` | follows a reference to its target | `reader.*` |
| `box` | enters the value that a box owns | `boxed.*` on a `Box` |
| `_` | all elements of a list, as one place | `slice[0]` |
| `Case` | the payload of a union case | only through `match` |
| `#3`, `#c7` | a cell of an arena, named after a `create` site or a call | `create(arena, v)` |
| `**`, `box**`, `_**` | a summary place of a recursive type | none |

A path is not always the text of the source. `boxed.*` on a box is the path `boxed.box`, and `items(l)[1]` is the path `l._`.

### Reference

A reference is a value that points into a place. There are four kinds:

- `*T` reads one value. It copies.
- `&T` writes one value. It moves.
- `[]T` reads the elements of a list. It copies.
- `[&]T` writes the elements of a list. It moves.

`*place` creates a read reference, and `&place` creates a write reference. `reference.*` is the place behind it. A plain place in an expression reads or moves the value itself.

```matcha
// Accepted.
var count = 1;
val reader = *count;
val value = reader.*;
val writer = &count;
writer.* = 2;
```

### Holder

A holder is a place that holds a reference. It can be a name, a field or a list element. It can also be the hidden name of a `for` loop, or a captured path inside a closure value. The checker records three facts for each holder: its targets, its loans and its parents.

### Target

A target is a place that a holder may point into. A holder can have several targets, for example after an `if`, or after a call whose arrow names two parameters.

### Arrow

An arrow is the relation "holder may point into target", written `holder -> target`.

1. In a body, the checker infers the arrows. After `val reader = *count;` the checker knows `reader -> count`.
2. In a signature, the code writes the arrows: `-> first.*` after a result, or `{ target -> point.* }` after a write reference parameter.

```matcha
// Accepted.
item pick(first: *int, second: *int): *int -> first.*, second.* = {
    return first;
};
var a = 1;
var b = 2;
val chosen = pick(*a, *b);
```

After the call, the checker knows `chosen -> a` and `chosen -> b`.

### Loan

A loan is the lock that a holder has on a place. There are three kinds:

- **shared**: from a read reference. It forbids writes, moves and frees of the place through other names.
- **unique**: from a write reference. It forbids every other access to the place.
- **keep**: from a call result or a closure, on a holder it was reached through. It keeps that holder in use, so the holder's own loans stay active. It forbids nothing.

A loan only counts while its holder is in use.

### Parent

A parent of a holder is a holder that the reference was reached through. `val inner = &outer.*;` gives `inner` the parent `outer`.

### In use

A holder is in use at a point if some path from that point reads its value before the holder gets a new value. Only a holder in use enforces its loans.

### Overlap

Two places overlap if one path starts with the other. `line` overlaps `line.from` and `line.from.x`. `line.from` does not overlap `line.to`. A summary place also overlaps every place inside it.

### Summary place

A summary place is one place that stands for many values. The checker cannot tell those values apart, so it treats them as one. The summary places are:

1. `l._`: every element of the list `l`.
2. An arena: every cell of the arena, when the checker cannot name the cell.
3. `a.#3`: every value that the `create` site 3 makes, in every run of the site.
4. `**`, `box**`, `_**`: the deeper values of a recursive type.

### Moving type and owner

A moving type is a type whose values move on assignment instead of being copied. An owner is a name that may still own a value that must be consumed before its scope ends. Rule MV1 lists the moving types. Rule OW1 lists the owner types.

## 3. Rules

The rules are grouped by topic. Each rule has a stable name: two letters for the topic and a number. The brackets give the old R numbers from RULES.md, and sometimes the slice decision that the rule comes from.

### 3.1 Places and overlap

#### PL1. Places overlap by path [R12]

1. A place is named by a path (see Concepts).
2. Fields are inline. A field step adds no access and follows no reference.
3. Two places overlap if one path starts with the other.
4. A loan on a place covers every place that overlaps it. A loan on `line.from` covers `line`, `line.from` and `line.from.x`. It does not cover `line.to`.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
item Line = structure {
    from: Point;
    to: Point;
};
var line = Line { from = Point { x = 0, y = 0 }, to = Point { x = 5, y = 5 } };
val start = &line.from;
line.to.x = 9;
start.*.x = 1;
```

```matcha
// Rejected on line 12: PL1 (checker R9).
item Point = structure {
    x: int;
    y: int;
};
item Line = structure {
    from: Point;
    to: Point;
};
var line = Line { from = Point { x = 0, y = 0 }, to = Point { x = 5, y = 5 } };
val start = &line.from;
line.from.x = 9;
start.*.x = 1;
```

#### PL2. An access through a path accesses every holder on it [R13]

1. An access to `p.*` also accesses the holder `p`, with the same mode.
2. So a write through `p.*` is a write to `p`, and a read through `p.*` is a read of `p`.
3. Otherwise a reader of `p` could see the value behind `p` change.

```matcha
// Accepted.
var x = 1;
var p = &x;
val reader = *p;
val seen = reader.*.*;
p.* = 3;
```

```matcha
// Rejected on line 5: PL2 (checker R8).
var x = 1;
var p = &x;
val reader = *p;
p.* = 3;
val seen = reader.*.*;
```

#### PL3. A store into a summary place merges [R11, R28, R43, R54, slice 10 decision 2]

1. A store replaces the old references in its place (a strong update) if two conditions hold. The store has exactly one possible place, and that place is not a summary place.
2. Otherwise the store merges the new references with the old ones (a weak update). The old targets stay.
3. This applies to assignments, `replace`, `append`, `create`, and stores that a callee makes through a parameter arrow.

```matcha
// Accepted.
var a = 1;
var b = 2;
var r = *a;
r = *b;
a = 3;
val v = r.*;
```

```matcha
// Rejected on line 7: PL3 (checker R8).
var a = 1;
var b = 2;
var refs = List(*a, *a);
val slots = mutableItems(refs);
slots[0] = *b;
a = 3;
val v = slots[1].*;
```

The store into `slots[0]` is a store into `refs._`, which stands for both elements. So `refs._` still points at `a`.

### 3.2 References and write capability

#### RF1. A reference points where it was created [R5, R11, R14]

1. `*place` and `&place` create a reference. Its holder gets the arrow `holder -> place`.
2. A copy of a reference takes over the targets of its source. It does not point at the source.
3. An assignment to a holder replaces its targets, as PL3 says.
4. Where paths meet, a holder has every target that it has on any path. A loan applies to all of them.

```matcha
// Accepted.
var a = 1;
var b = 2;
var first = *a;
val second = first;
first = *b;
b = 3;
val v = second.*;
```

```matcha
// Rejected on line 8: RF1 (checker R8).
var a = 1;
var b = 2;
var r = *a;
if ? {
    r = *b;
}
b = 3;
val v = r.*;
```

#### RF2. Writing needs write capability [R2, R20, R26]

1. A write needs a writable place.
2. A name is writable if it is a `var`.
3. A field is writable if the value that holds it is writable. So a field of a `val` is frozen, unless it is reached through a write reference.
4. `reference.*` is writable if the reference is a write reference. Every reference on the path must be a write reference.
5. The value in a box is writable if the box is writable.
6. A `val` that holds a write reference can still write through it.
7. These are writes: an assignment, `&place`, `replace`, `append`, `mutableItems`, `match &`, a closure that writes a captured place, and a call of such a closure.

```matcha
// Accepted.
var x = 1;
val writer = &x;
writer.* = 2;
```

```matcha
// Rejected on line 5: RF2 (checker R2).
var x = 1;
val writer = &x;
val reader = *writer;
val deep = &reader.*.*;
```

`reader` is a read reference to a write reference. A write reference through it would give write access through a read reference.

### 3.3 Copies and moves

#### MV1. Some types move [R3, R18, R31, R35, R49]

1. These types copy:
   - `int`, `*T` and `[]T`
   - a plain `structure` and a plain `union`
   - a closure that only reads
   - a type parameter marked `Copyable`
2. These types move:
   - `&T` and `[&]T`
   - a `moving structure` and a `moving union`
   - `Box<T>`, `List<T>`, `File` and `Arena`
   - a closure that writes a captured place or owns moved values
   - a function type written in the code
   - an unmarked type parameter
3. A structure that holds a moving field must be declared `moving structure` (type rule). A union with a moving case must be a `moving union` (type rule, see UN1).

```matcha
// Accepted.
item Lever = moving structure {
    handle: &int;
    spare: int;
};
var target = 1;
val lever = Lever { handle = &target, spare = 2 };
```

```matcha
// Rejected on line 2: MV1 (checker type R18).
item Lever = structure {
    handle: &int;
    spare: int;
};
var target = 1;
val lever = Lever { handle = &target, spare = 2 };
```

#### MV2. A move consumes its source [R3, R4, R16]

1. An assignment, a binding or a `^` argument of a moving type moves the value. The source name is consumed.
2. A consumed name cannot be used again (R4), until an assignment gives it a new value.
3. A name that is moved on some path counts as moved afterwards, until every path assigns it again.
4. A move inside a loop body is a second move in the next iteration.

```matcha
// Accepted.
var x = 1;
var first = &x;
val second = first;
second.* = 2;
first = &x;
first.* = 3;
```

```matcha
// Rejected on line 7: MV2 (checker R4).
var x = 1;
var first = &x;
if ? {
    val second = first;
}
first.* = 3;
```

#### MV3. A move comes out of a name only [R3, R18]

1. A moving value cannot be moved out of a field.
2. It cannot be moved out of a place behind a reference.
3. `replace` is the way to take a moving value out of such a place (see OW7).

```matcha
// Accepted.
item Lever = moving structure {
    handle: &int;
    spare: int;
};
var target = 1;
var other = 2;
var lever = Lever { handle = &target, spare = 2 };
val taken = replace(&lever.handle, &other);
taken.* = 5;
```

```matcha
// Rejected on line 8: MV3 (checker R3).
item Lever = moving structure {
    handle: &int;
    spare: int;
};
var target = 1;
var lever = Lever { handle = &target, spare = 2 };
val taken = lever.handle;
```

#### MV4. Parameters take ownership with `^` [R3 for parameters]

1. A by-value parameter of a moving type needs `^` (type rule). Its argument needs `^` too.
2. A `&T` parameter takes a write reference, and the call moves it (MV2).
3. To keep a write reference, pass a reborrow: `bump(&writer.*)`. Rule FN7 says when the reborrow ends.

```matcha
// Accepted.
item bump(counter: &int): unit = {
    counter.* = counter.* + 1;
};
var count = 0;
val writer = &count;
bump(&writer.*);
bump(writer);
```

```matcha
// Rejected on line 8: MV4 (checker R4).
item bump(counter: &int): unit = {
    counter.* = counter.* + 1;
};
var count = 0;
val writer = &count;
bump(writer);
bump(writer);
```

### 3.4 In use

#### US1. A holder is in use until the last read of its value [R6, R15]

1. A holder is in use from its creation to the last read of its value, on any path.
2. Reads count in evaluation order, also later in the same statement.
3. Reads count also through references created later, as in `second.*.*` where `second = *first`.
4. A call reads what its arguments reach (FN6).
5. A value read in a later loop iteration is in use at the end of the current one.
6. An assignment that gives a holder a new value for sure ends the old value's use.

```matcha
// Accepted.
var target = 1;
val writer = &target;
writer.* = 2;
val copy = target;
```

```matcha
// Rejected on line 4: US1 (checker R9).
var target = 1;
val writer = &target;
writer.* = target;
```

The value `target` is read before the write through `writer`, which is still to come.

```matcha
// Rejected on line 6: US1 (checker R8).
var a = 1;
val reader = *a;
while ? {
    val v = reader.*;
    a = 2;
}
```

The next iteration reads `reader` again.

#### US2. A holder in use keeps its chain in use [R7, R6]

1. A holder in use keeps every place it points into in use.
2. A place in use keeps every holder inside it in use.
3. Both steps repeat, so a whole chain of references stays in use.
4. So reading a value reads every reference inside it.

```matcha
// Accepted.
var target = 1;
var first = *target;
val second = *first;
val v = second.*.*;
target = 2;
```

```matcha
// Rejected on line 5: US2 (checker R8).
var target = 1;
var first = *target;
val second = *first;
target = 2;
val v = second.*.*;
```

```matcha
// Rejected on line 7: US2 (checker R8).
item Holder = structure {
    seen: *int;
};
var target = 1;
val holder = Holder { seen = *target };
target = 2;
val copy = holder;
```

Copying `holder` reads the reference in `holder.seen`.

#### US3. A value under construction holds its references [R19, R52 decision 2]

1. References inside a value that is still being built belong to no name yet.
2. They are in use until the end of the statement.
3. The borrows in the arguments of a call are held the same way, until the call returns.

```matcha
// Accepted.
item Lever = moving structure {
    handle: &int;
    spare: int;
};
var target = 1;
val lever = Lever { handle = &target, spare = 2 };
```

```matcha
// Rejected on line 7: US3 (checker R9).
item Lever = moving structure {
    handle: &int;
    spare: int;
};
var target = 1;
val lever = Lever { handle = &target, spare = target };
```

### 3.5 Read and write locks

#### LK1. A shared loan forbids writes [R8, R3]

1. A holder with a shared loan on a place locks the place while the holder is in use.
2. Then no other name can write the place, borrow it with `&`, move it or free it.
3. A move counts as a write.
4. Reads and other read references are allowed.

```matcha
// Accepted.
var x = 1;
val first = *x;
val second = *x;
val copy = x;
val sum = first.* + second.*;
```

```matcha
// Rejected on line 4: LK1 (checker R8).
var x = 1;
val reader = *x;
x = 2;
val v = reader.*;
```

#### LK2. A unique loan forbids every other access [R9]

1. While a holder with a unique loan on a place is in use, no other name can use the place.
2. No other name can read it, write it, borrow it, move it or free it.

```matcha
// Accepted.
var x = 1;
var y = 2;
val writer = &x;
val copy = y;
writer.* = copy;
```

```matcha
// Rejected on line 4: LK2 (checker R9).
var x = 1;
val writer = &x;
val reader = *x;
writer.* = 2;
```

#### LK3. An access through a holder is exempt from its loans [R9, checker `accessCell`]

1. An access through a holder does not conflict with the loans of that holder.
2. It also does not conflict with the loans of every parent of that holder, and their parents.
3. So `writer.* = 2` writes `x` through `writer`, although `writer` has a unique loan on `x`.
4. A reborrow `&writer.*` is a new holder with `writer` as its parent. While it is in use, `writer` cannot be used directly.

```matcha
// Accepted.
var x = 1;
val writer = &x;
val again = &writer.*;
again.* = 2;
writer.* = 3;
```

```matcha
// Rejected on line 5: LK3 (checker R9).
var x = 1;
val writer = &x;
val again = &writer.*;
writer.* = 3;
again.* = 2;
```

#### LK4. A direct borrow also locks the holders on its path [R2, R52 "Left out", checker `evaluateExpression` case `borrow`]

1. A borrow written in the code, such as `&keeper.*.count`, takes a loan on its target.
2. It also takes a loan of the same kind on every holder on its path, here `keeper`.
3. A call result (FN7) and a closure (CL1) take only keep loans on those holders. A `create` takes shared loans on the holders on its arena path.
4. This rule is stricter than needed. Section 6 lists it.

```matcha
// Accepted.
item Stock = structure {
    count: int;
    total: int;
};
var depot = Stock { count = 1, total = 2 };
val keeper = &depot;
val held = &keeper.*.count;
held.* = 3;
keeper.*.total = 5;
```

```matcha
// Rejected on line 9: LK4 (checker R9).
item Stock = structure {
    count: int;
    total: int;
};
var depot = Stock { count = 1, total = 2 };
val keeper = &depot;
val held = &keeper.*.count;
keeper.*.total = 5;
held.* = 3;
```

### 3.6 Scopes and frees

#### SC1. A reference cannot outlive its place [R1, R10]

1. A local is freed at the end of the block that declares it.
2. A branch body, a loop body and a `match` arm are blocks.
3. Names of the program body end at the end of the program. Parameters and locals of a function end at the end of its body.
4. A place cannot be freed while a holder with a shared or unique loan into it is in use.
5. The error is reported at the next use of that holder, not at the end of the block.

```matcha
// Accepted.
var cursor = 1;
var reader = *cursor;
{
    val inner = 2;
    reader = *inner;
    val v = reader.*;
}
```

```matcha
// Rejected on line 8: SC1 (checker R10).
var cursor = 1;
var reader = *cursor;
{
    val inner = 2;
    reader = *inner;
}
val v = reader.*;
```

#### SC2. A loop body frees its locals in every iteration [R17]

1. A name declared in a loop body is freed at the end of every iteration.
2. A reference into it cannot be used after the loop, or in the next iteration.

```matcha
// Accepted.
var a = 1;
var reader = *a;
while ? {
    val local = 2;
    reader = *local;
    val v = reader.*;
}
```

```matcha
// Rejected on line 5: SC2 (checker R10).
var a = 1;
var reader = *a;
while ? {
    val v = reader.*;
    val local = 2;
    reader = *local;
}
```

### 3.7 Functions, arrows and calls

#### FN1. A call uses the signature only [R21 to R24, R51]

1. A function body is checked once against its signature.
2. A call is checked with the signature only, never with the body.
3. So recursion needs no rule of its own.

```matcha
// Accepted.
item countDown(counter: &int): unit = {
    if ? {
        counter.* = counter.* + 1;
        countDown(&counter.*);
    }
};
var steps = 0;
countDown(&steps);
val total = steps;
```

```matcha
// Rejected on line 8: FN1 (checker R8).
item pick(first: *int, second: *int): *int -> first.*, second.* = {
    return first;
};
var a = 1;
var b = 2;
val chosen = pick(*a, *b);
b = 3;
val v = chosen.*;
```

The body never returns `second`, but the signature allows it.

#### FN2. A result points where its arrows say [R21]

1. Every reference in a result needs an arrow (type rule).
2. An arrow starts at a parameter and follows at least one reference: `-> point.*.x`. It cannot name the parameter itself (type rule).
3. A structure result can give one arrow per field: `Pair { start -> first.*, end -> second.* }`.
4. At every `return`, every reference in the result must point within a place that an arrow names.
5. So a function cannot return a reference to a local or to a by-value parameter.

```matcha
// Accepted.
item keepInput(input: *int): *int -> input.* = {
    return input;
};
var a = 1;
val kept = keepInput(*a);
```

```matcha
// Rejected on line 4: FN2 (checker R21).
item leak(input: *int): *int -> input.* = {
    val local = 5;
    return *local;
};
```

```matcha
// Rejected on line 2: FN2 (checker type R21).
item noArrow(input: *int): *int = {
    return input;
};
```

#### FN3. A plain arrow stays inside the value [R24, slice 16 decision 1]

1. An arrow allows every place inside the place it names.
2. Inside means through fields, box values and list elements. It does not mean through references.
3. So `-> pair.*` does not allow `pair.*.start.*`. That needs `-> pair.*.start.*` or `-> pair.*.*` (FN4).
4. At a call, the result's loan covers the whole place that the arrow names. When the result is followed, the target narrows to the places inside it of the referenced type.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
item getX(point: *Point): *int -> point.* = {
    return *point.*.x;
};
var spot = Point { x = 1, y = 2 };
val x = getX(*spot);
val v = x.*;
```

```matcha
// Rejected on line 11: FN3 (checker R21).
item Point = structure {
    x: int;
    y: int;
};
item Pair = structure {
    start: *Point;
    end: *Point;
};
item getStart(pair: *Pair): *Point -> pair.* = {
    return pair.*.start;
};
```

```matcha
// Rejected on line 11: FN3 (checker R8).
item Point = structure {
    x: int;
    y: int;
};
item getX(point: *Point): *int -> point.* = {
    return *point.*.x;
};
var spot = Point { x = 1, y = 2 };
val x = getX(*spot);
spot.y = 3;
val v = x.*;
```

The arrow `-> point.*` covers all of `spot`. The arrow `-> point.*.x` would cover only `spot.x`.

#### FN4. `.*` at the end of an arrow follows references transitively [R55, R36, slice 4 language 6]

1. In an arrow, `.*` on a reference follows the reference. `.*` on a box enters the value in the box.
2. `.*` at the end of an arrow, on a structure, means every place that the references inside it point at.
3. That is transitive: it also means every place that the references in those places point at, and so on.
4. The callee checks with that set, and the caller resolves the arrow to the same set.
5. On a type parameter, `.*` has the meaning of GN2.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
item Pair = structure {
    start: *Point;
    end: *Point;
};
item getStart(pair: *Pair): *Point -> pair.*.* = {
    return pair.*.start;
};
var a = Point { x = 1, y = 2 };
var b = Point { x = 3, y = 4 };
val both = Pair { start = *a, end = *b };
val s = getStart(*both);
val v = s.*.x;
b.x = 5;
```

```matcha
// Rejected on line 17: FN4 (checker R8).
item Point = structure {
    x: int;
    y: int;
};
item Pair = structure {
    start: *Point;
    end: *Point;
};
item getStart(pair: *Pair): *Point -> pair.*.* = {
    return pair.*.start;
};
var a = Point { x = 1, y = 2 };
var b = Point { x = 3, y = 4 };
val both = Pair { start = *a, end = *b };
val s = getStart(*both);
b.x = 5;
val v = s.*.x;
```

#### FN5. Parameter arrows add targets [R22]

1. Only a write reference parameter can have arrows (type rule).
2. A parameter arrow says where the references behind the parameter may point after the call: `selection: &Selection { target -> point.* }` or `list: &List<T> -> item.*`.
3. The body checks this at every exit. Each reference behind a write reference parameter must point where it pointed before, or within a place that an arrow names.
4. At the call, the arrows add targets to the caller's place. They never replace the old targets, because the body may store on some paths only.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
item Selection = structure {
    target: *Point;
};
item select(selection: &Selection { target -> point.* }, point: *Point): unit = {
    selection.*.target = point;
};
```

```matcha
// Rejected on line 11: FN5 (checker R22).
item Point = structure {
    x: int;
    y: int;
};
item Selection = structure {
    target: *Point;
};
item select(selection: &Selection, point: *Point): unit = {
    selection.*.target = point;
};
```

```matcha
// Rejected on line 16: FN5 (checker R8).
item Point = structure {
    x: int;
    y: int;
};
item Selection = structure {
    target: *Point;
};
item select(selection: &Selection { target -> point.* }, point: *Point): unit = {
    selection.*.target = point;
};
var left = Point { x = 1, y = 1 };
var right = Point { x = 2, y = 2 };
var chosen = Selection { target = *left };
select(&chosen, *right);
left.x = 4;
val x = chosen.target.*.x;
```

After the call, `chosen.target` may still point at `left`.

#### FN6. A call reads everything its arguments reach [R23]

1. A call may read every value that its arguments reach, through any number of references.
2. So the call is a use of all of them (US1).

```matcha
// Accepted.
item Holder = structure {
    seen: *int;
};
item look(given: *Holder): int = {
    return given.*.seen.*;
};
var target = 1;
var holder = Holder { seen = *target };
val v = look(*holder);
target = 2;
```

```matcha
// Rejected on line 10: FN6 (checker R8).
item Holder = structure {
    seen: *int;
};
item look(given: *Holder): int = {
    return given.*.seen.*;
};
var target = 1;
var holder = Holder { seen = *target };
target = 2;
val v = look(*holder);
```

#### FN7. A call result holds only what its arrows name [R52]

1. A borrow passed to a call ends when the call returns. That includes a reborrow such as `&keeper.*`.
2. Until the call returns, the borrows are held like a value under construction (US3). A later argument of the same call still conflicts with them.
3. After the call, the result has loans only on the places that its arrows resolve to.
4. The result also has keep loans on the holders its arguments were reached through. So those holders stay in use (US2), but the result does not lock them.
5. References that the callee stored through parameter arrows (FN5) follow the same rule. They belong to the places they were stored in.
6. The call itself still reads everything its arguments reach (FN6).

```matcha
// Accepted.
item Stock = structure {
    count: int;
    total: int;
};
item reserve(stock: &Stock, amount: int): &int -> stock.*.count = {
    stock.*.total = stock.*.total + amount;
    return &stock.*.count;
};
var depot = Stock { count = 0, total = 0 };
val keeper = &depot;
val held = reserve(&keeper.*, 3);
keeper.*.total = 5;
held.* = 1;
```

```matcha
// Rejected on line 13: FN7 (checker R9).
item Stock = structure {
    count: int;
    total: int;
};
item reserve(stock: &Stock, amount: int): &int -> stock.*.count = {
    stock.*.total = stock.*.total + amount;
    return &stock.*.count;
};
var depot = Stock { count = 0, total = 0 };
val keeper = &depot;
val held = reserve(&keeper.*, 3);
depot.total = 5;
held.* = 1;
```

`held` keeps `keeper` in use, and `keeper` has a unique loan on all of `depot`. A write to `keeper.*.count` is rejected too, because `held` has a unique loan on `depot.count`.

### 3.8 Heap values

#### HP1. The value in a box is part of the box [R25, R26, R27]

1. The value in box `b` is the inline place `b.box`, like a field.
2. An access to a place inside the box is also an access to the box `b`, with the same mode. A field step does no such access.
3. So a loan inside the box conflicts with a write to any other place inside it. A unique loan inside the box conflicts with any other access inside it. Section 6 lists this as K4.
4. Freeing `b` frees its value (SC1). Moving or assigning `b` is a write that overlaps every reference into its value (LK1, LK2).
5. Assigning a new box drops the old one. LK1 and LK2 reject that while a reference into the old value is in use.
6. The value in a box is writable if the box is writable (RF2).

```matcha
// Accepted.
var boxed = Box(1);
val inside = &boxed.*;
inside.* = 2;
boxed = Box(3);
val v = boxed.*;
```

```matcha
// Rejected on line 4: HP1 (checker R8).
var boxed = Box(1);
val inside = *boxed.*;
val moved = boxed;
val v = inside.*;
```

#### HP2. All elements of a list are one place [R28]

1. The checker cannot tell indexes apart. Every element of list `l` is the one place `l._`.
2. So a reference to one element conflicts with a write to any other element.

```matcha
// Accepted.
var numbers = List(1, 2);
val reader = items(numbers);
val first = *reader[0];
val second = *reader[1];
val sum = first.* + second.*;
```

```matcha
// Rejected on line 5: HP2 (checker R8).
var numbers = List(1, 2);
val reader = items(numbers);
val second = *reader[1];
val writer = mutableItems(numbers);
writer[0] = 5;
val v = second.*;
```

#### HP3. A slice borrows the elements [R28, slice 6 language 2 and 3]

1. `items(l)` makes a read slice `[]T`. Its holder has a shared loan on `l._`.
2. `mutableItems(l)` makes a write slice `[&]T` with a unique loan on `l._`. It needs a writable list (RF2).
3. A read slice copies, and a write slice moves.
4. `slice[i]` names the place `l._`. An index needs a slice. A list has no index of its own.

```matcha
// Accepted.
var numbers = List(1, 2);
val writer = mutableItems(numbers);
writer[0] = 5;
```

```matcha
// Rejected on line 3: HP3 (checker R2).
val numbers = List(1, 2);
val writer = mutableItems(numbers);
```

#### HP4. A `for` loop holds its slice for the whole loop [R29]

1. `for x in slice { }` keeps the slice in a hidden holder for the whole loop.
2. Each iteration borrows an element through it: `x` is `*T` from `[]T`, and `&T` from `[&]T`.
3. So the list stays locked in every iteration, and the body cannot grow it.

```matcha
// Accepted.
var numbers = List(1, 2);
for number in mutableItems(numbers) {
    number.* = number.* + 1;
}
append(numbers, 3);
```

```matcha
// Rejected on line 4: HP4 (checker R8).
var numbers = List(1, 2);
for number in items(numbers) {
    append(numbers, number.*);
}
```

#### HP5. Growing a list is a write to the whole list [R30]

1. `append` may move the buffer, so it is a write to the list.
2. LK1 and LK2 reject it while a slice, an element reference or a loop over the list is in use.

```matcha
// Accepted.
var numbers = List(1, 2);
val reader = items(numbers);
val v = reader[0];
append(numbers, 3);
```

```matcha
// Rejected on line 4: HP5 (checker R8).
var numbers = List(1, 2);
val reader = items(numbers);
append(numbers, 3);
val v = reader[0];
```

### 3.9 Closures

#### CL1. A closure captures places [R53, R31]

1. A closure captures each outer path that it uses, such as `counter.*` or `stats.hits`.
2. A path is a name followed by fields and `*`. `*` follows a reference or enters a box. An index ends the path: `values[0]` captures `values`.
3. A path inside another captured path is left out. The outer path gets the stronger mode.
4. The mode is write if the body writes the place, and read otherwise.
5. Creating the closure borrows each path once, like `*path` or `&path`. So RF2 applies: `&counter.*` is allowed when `counter` holds a write reference, even in a `val`.
6. `[^name]` in front of the closure moves the whole name in instead.
7. The closure resolves each path once, when it is created. A closure over `counter.*` keeps the old target of `counter`, also after `counter` gets a new value.
8. The closure holds the loans until its last use. Like a call result (FN7), it holds only keep loans on the holders on each path.
9. Two closures with disjoint paths do not conflict. Two closures that write the same path conflict (LK2).

```matcha
// Accepted.
item Stats = structure {
    hits: int;
    misses: int;
};
var stats = Stats { hits = 0, misses = 0 };
var hit = () => {
    stats.hits = stats.hits + 1;
};
var miss = () => {
    stats.misses = stats.misses + 1;
};
hit();
miss();
hit();
```

```matcha
// Accepted.
var count = 0;
var other = 0;
var counter = &count;
var bump = () => {
    counter.* = counter.* + 1;
};
bump();
counter = &other;
bump();
```

```matcha
// Rejected on line 8: CL1 (checker R9).
var count = 0;
var counter = &count;
var bump = () => {
    counter.* = counter.* + 1;
};
bump();
count = 5;
bump();
```

#### CL2. A closure type says what the closure owns and writes [R31, FINDINGS "Changes to the design" 5]

1. A closure that writes a captured place, or owns moved values, is a moving type (MV1).
2. A function type written in the code, such as `(int) => unit`, stands for any closure. So it counts as owning.
3. A value goes into a place only if the place's type allows at least what the closure writes and owns (type rule).
4. So a closure behind a reference can be called, but not copied out (MV3).

```matcha
// Accepted.
item run(action: &(int) => unit): unit = {
    action(1);
};
```

```matcha
// Rejected on line 3: CL2 (checker R3).
item run(action: &(int) => unit): unit = {
    var copy = action.*;
};
```

#### CL3. Calling a closure that writes is a write [R32]

1. Calling a closure that writes a captured place is a write to the closure.
2. So it needs a `var`, or a write reference to the closure (RF2).
3. A `*` parameter of a function type cannot take such a closure (type rule).

```matcha
// Accepted.
var total = 0;
var add = (n: int) => {
    total = total + n;
};
add(1);
```

```matcha
// Rejected on line 6: CL3 (checker R2).
var total = 0;
val add = (n: int) => {
    total = total + n;
};
add(1);
```

```matcha
// Rejected on line 9: CL3 (checker type R32).
item apply(action: *(int) => unit): unit = {
    action(1);
};
var sum = 0;
var addToSum = (n: int) => {
    sum = sum + n;
};
apply(*addToSum);
```

#### CL4. A closure body cannot take from its captures [R33, R38, slice 9 decisions 2 and 3]

1. A closure body is checked like a function body. Each captured path stands for an unknown outer place, like a parameter.
2. The body cannot move a captured value out (R3). It cannot `free`, `close` or `drain` a captured name either (R3).
3. The body cannot overwrite a captured owner (R38), because it cannot know whether the capture still owns its value.
4. The body cannot store a new reference into a captured place, because a closure type has no arrows to say so (R33).
5. A closure parameter is passed by value without `^`, so the body owns it (OW1).
6. The result of a closure may point into its captured places, and everything they reach.

```matcha
// Accepted.
var boxed = Box(1);
val peek = () => {
    val inside = *boxed.*;
    return inside.*;
};
val v = peek();
```

```matcha
// Rejected on line 4: CL4 (checker R3).
var boxed = Box(1);
val steal = () => {
    var stolen = boxed;
    return 0;
};
```

```matcha
// Rejected on line 7: CL4 (checker R33).
var a = 1;
var b = 2;
var reader = *a;
var retarget = () => {
    reader = *b;
};
```

#### CL5. A call through a closure reads what its captures reach [R34]

1. A call through a closure reads every value that its captured places reach (FN6).
2. Its result points into the closure, and into everything its captured places reach.

```matcha
// Accepted.
var count = 1;
val peek = () => {
    return *count;
};
val seen = peek();
val v = seen.*;
count = 2;
```

```matcha
// Rejected on line 7: CL5 (checker R8).
var count = 1;
val peek = () => {
    return *count;
};
val seen = peek();
count = 2;
val v = seen.*;
```

### 3.10 Generics

#### GN1. A generic function is checked once [R35]

1. A generic function is checked once, with `T` unknown.
2. A value of an unmarked `T` may only be moved.
3. `T: Copyable` allows copies. A call that gives a `Copyable` parameter a moving type is an error (type rule).
4. A value of `T` may hold references. So every result of type `T` needs an arrow (FN2).
5. A call infers `T` from the arguments.

```matcha
// Accepted.
item first<T: Copyable>(values: []T): T -> values[_].* = {
    return values[0];
};
var numbers = List(1, 2);
val head = first(items(numbers));
```

```matcha
// Rejected on line 3: GN1 (checker R3).
item first<T>(values: []T): T -> values[_].* = {
    return values[0];
};
```

```matcha
// Rejected on line 6: GN1 (checker type R35).
item first<T: Copyable>(values: []T): T -> values[_].* = {
    return values[0];
};
var boxes = List(Box(1), Box(2));
val head = first(items(boxes));
```

#### GN2. `.*` on a type parameter means wherever its references point [R36, R55]

1. `.*` on a value of `T` means every place that its references point at.
2. For a reference, that is its target. For a structure, the targets of its references. For a box, the targets of the references inside it. For a value without references, nothing.
3. The declared signature decides this meaning, whatever type `T` has at a call.
4. At a call, the checker resolves the arrow with the type that the call gives `T`.
5. A generic body cannot follow references inside a `T`.

```matcha
// Accepted.
item first<T: Copyable>(values: []T): T -> values[_].* = {
    return values[0];
};
var a = 1;
var b = 2;
var refs = List(*a, *b);
val head = first(items(refs));
val v = head.*;
a = 3;
```

```matcha
// Rejected on line 9: GN2 (checker R8).
item first<T: Copyable>(values: []T): T -> values[_].* = {
    return values[0];
};
var a = 1;
var b = 2;
var refs = List(*a, *b);
val head = first(items(refs));
a = 3;
val v = head.*;
```

### 3.11 Explicit frees and resources

#### OW1. Every owner is consumed on every path [R37]

1. A value that contains a `File` is an owner in both modes.
2. In explicit mode, a value that owns memory is an owner too:
   - `Box`, `List` and `Arena`
   - a closure that owns moved values
   - a structure or union with such a part
   - a value of an unmarked type parameter
3. An owner must be consumed on every path before its scope ends: moved, freed, closed or drained.
4. The check runs at these points:
   - for a local, at the end of its block
   - for a loop binding, at the end of each iteration
   - for the locals and owned parameters of a function or closure, at the end of its body
   - for a name of the program body, at the end of the program
5. An expression statement cannot drop an owner.

```matcha
// Accepted.
explicit frees;
var boxed = Box(1);
defer free(boxed);
val v = boxed.*;
```

```matcha
// Rejected on line 6: OW1 (checker R37).
explicit frees;
var boxed = Box(1);
if ? {
    free(boxed);
}
```

#### OW2. An assignment cannot drop an owner [R38]

1. An assignment cannot overwrite an owner.
2. A name is an owner if it may still own its value on some path. Any other place is an owner if its type is an owner type.
3. `replace` is the way to overwrite one (OW7).

```matcha
// Accepted.
explicit frees;
var boxed = Box(1);
val old = replace(&boxed, Box(2));
free(old);
free(boxed);
```

```matcha
// Rejected on line 4: OW2 (checker R38).
explicit frees;
var boxed = Box(1);
boxed = Box(2);
free(boxed);
```

#### OW3. `free` and `close` consume their name [R39]

1. `free(x)` frees all memory that the name `x` owns, recursively. It needs a value without a `File` (type rule).
2. `close(f)` closes a `File` (type rule).
3. Both consume the name like a move. A move is a write, so LK1 and LK2 apply.
4. `free` of a reference or an `int` is allowed. It consumes the name and frees nothing.

```matcha
// Accepted.
explicit frees;
var boxed = Box(1);
val inside = *boxed.*;
val v = inside.*;
free(boxed);
```

```matcha
// Rejected on line 5: OW3 (checker R8).
explicit frees;
var boxed = Box(1);
val inside = *boxed.*;
free(boxed);
val v = inside.*;
```

#### OW4. `defer` runs at the end of the scope [R39, R46]

1. `defer free(x);` and `defer close(x);` run the statement at the end of the enclosing block, function body, closure body or program body.
2. Deferred statements run before the names of the scope end, in reverse order.
3. In a function body, they run after the return value is evaluated.
4. An error in a deferred statement is reported at the line of the `defer`.

```matcha
// Accepted.
explicit frees;
item total(^numbers: List<int>): int = {
    defer free(numbers);
    val reader = items(numbers);
    return reader[0];
};
var values = List(1, 2);
val sum = total(^values);
```

```matcha
// Rejected on line 7: OW4 (checker R8).
explicit frees;
var outer = 0;
var reader = *outer;
{
    var boxed = Box(1);
    defer free(boxed);
    reader = *boxed.*;
}
val v = reader.*;
```

#### OW5. A `File` sits in few places [R40]

1. A `File` can be a local, a parameter, a result or an element of a list. A reference or a slice can point at it.
2. A `File` cannot be a structure field or a union payload. It cannot sit inside a `Box`, be captured with `^`, or be a type argument (type rules).

```matcha
// Accepted.
val file = open();
val bytes = size(file);
close(file);
```

```matcha
// Rejected on line 2: OW5 (checker type R40).
item Log = moving structure {
    file: File;
};
```

#### OW6. `drain` moves each element out [R41]

1. `for x in drain(l) { }` moves the list out of the name `l`, which must be a name of a list type.
2. Each iteration moves one element into `x`. The body must consume `x` by the end of the iteration (OW1).
3. The loop frees the buffer itself.

```matcha
// Accepted.
explicit frees;
var boxes = List(Box(1), Box(2));
for boxed in drain(boxes) {
    free(boxed);
}
```

```matcha
// Rejected on line 6: OW6 (checker R37).
explicit frees;
var boxes = List(Box(1), Box(2));
for boxed in drain(boxes) {
    val v = boxed.*;
}
```

#### OW7. `replace` swaps a value [R42]

1. `replace(&place, value)` writes `value` into `place` and gives back the old value.
2. It needs a writable place (RF2).
3. It is a write to the place, so LK1 and LK2 apply.
4. The receiver owns the old value.

```matcha
// Accepted.
explicit frees;
var boxed = Box(1);
val inside = *boxed.*;
val v = inside.*;
val old = replace(&boxed, Box(2));
free(old);
free(boxed);
```

```matcha
// Rejected on line 5: OW7 (checker R8).
explicit frees;
var boxed = Box(1);
val inside = *boxed.*;
val old = replace(&boxed, Box(2));
val v = inside.*;
free(old);
free(boxed);
```

### 3.12 Arenas and `new` arrows

#### AR1. A value from an arena is a borrow [R43]

1. `create(a, v)` moves `v` into a new cell of the arena and gives a `*T` to it. `createMutable(a, v)` gives a `&T`.
2. The cell is the place `a.#<id>`, named after the `create` site. One site gives one place for all its runs (PL3 makes stores into it weak).
3. `v` must own nothing (type rule).
4. `create` reads only the allocation state `a.#alloc`. So it does not conflict with references into the arena's cells.
5. Freeing, moving, writing or borrowing the whole arena overlaps every cell in it.
6. In automatic mode, an arena is freed at the end of its scope. In explicit mode, it must be freed (OW1).

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
val arena = Arena();
val first = createMutable(arena, Point { x = 1, y = 2 });
val second = createMutable(arena, Point { x = 3, y = 4 });
first.*.x = second.*.x;
```

```matcha
// Rejected on line 8: AR1 (checker R9).
item Point = structure {
    x: int;
    y: int;
};
val arena = Arena();
val first = createMutable(arena, Point { x = 1, y = 2 });
val moved = arena;
first.*.x = 5;
```

```matcha
// Rejected on line 3: AR1 (checker type R43).
val arena = Arena();
val cell = create(arena, Box(1));
```

#### AR2. A `new` arrow gives each call a new cell [R44, R51]

1. `-> new a.*` needs `a` to be a `*Arena` or `&Arena` parameter, and the result to be one reference (type rules).
2. In the body, the result may only point into cells that this body created in the arena. These are `a.*.#<id>` from a `create`, and `a.*.#c<id>` from a call with a `new` arrow.
3. At the call, the result points at the new place `<arena>.#c<call id>`. It overlaps no other cell of the arena.
4. One call site gives one place for all its runs, in a loop or through recursion.
5. A plain arrow `-> a.*` resolves to the whole arena.

```matcha
// Accepted.
item Point = structure {
    x: int;
    y: int;
};
item make(cells: *Arena): *Point -> new cells.* = {
    return create(cells.*, Point { x = 1, y = 2 });
};
val arena = Arena();
val first = make(*arena);
val second = make(*arena);
val v = first.*.x + second.*.x;
```

```matcha
// Rejected on line 7: AR2 (checker R44).
item Point = structure {
    x: int;
    y: int;
};
item fake(cells: *Arena, given: *Point): *Point -> new cells.* = {
    return given;
};
```

#### AR3. A callee can store references into an arena [slice 10 decisions 3 and 4, R22]

1. A callee may store references into the cells of an arena behind a parameter.
2. A reference into the same arena needs no arrow.
3. Any other reference needs an arrow on a `&Arena` parameter (FN5).
4. At the call, these targets go to the hidden holder `<arena>.#refs`. Its loans are unique, because the stored references may be write references.
5. A reference read from a cell points where its holder says, plus the targets of `<arena>.#refs`. If the checker cannot name the cell, it may also point at any target of any reference in the arena.

```matcha
// Accepted.
item Link = structure {
    target: *int;
};
item remember(cells: &Arena -> value.*, value: *int): *Link -> new cells.* = {
    return create(cells.*, Link { target = value });
};
var arena = Arena();
var a = 1;
val link = remember(&arena, *a);
val v = link.*.target.*;
```

```matcha
// Rejected on line 7: AR3 (checker R22).
item Link = structure {
    target: *int;
};
item remember(cells: &Arena, value: *int): *Link -> new cells.* = {
    return create(cells.*, Link { target = value });
};
```

### 3.13 Exits, errors and `errdefer`

#### EX1. An exit leaves every block [R45]

1. `return`, `fail;` and a `try` whose call fails leave every enclosing block of the function, from the inner one to the outer one.
2. Each block runs the deferred statements registered so far. Then its names declared so far end. SC1 and OW1 apply there.
3. FN5 applies at every exit, also an error exit.
4. A `return` evaluates its value first, and FN2 checks it there.
5. A function with a result still ends with its final `return`. Every earlier `return` gives a value of the result type (type rule).
6. An error for OW1 on an exit is reported at the line of the exit.

```matcha
// Accepted.
explicit frees;
item consume(^boxed: Box<int>): unit = {
    defer free(boxed);
    if ? {
        return;
    }
};
```

```matcha
// Rejected on line 5: EX1 (checker R37).
explicit frees;
item consume(^boxed: Box<int>): unit = {
    if ? {
        return;
    }
    free(boxed);
};
```

#### EX2. `errdefer` runs only on an error [R46]

1. An `errdefer` statement runs only on an exit through an error.
2. A `defer` statement runs on every exit.
3. At the normal end of a block, only `defer` runs.
4. An `errdefer` in a closure, or in a function without `!`, is allowed. It never runs.

```matcha
// Accepted.
explicit frees;
item build(): Box<int> ! = {
    var boxed = Box(1);
    errdefer free(boxed);
    if ? {
        fail;
    }
    return boxed;
};
val made = try build();
free(made);
```

```matcha
// Rejected on line 5: EX2 (checker R4).
explicit frees;
item build(): Box<int> ! = {
    var boxed = Box(1);
    defer free(boxed);
    if ? {
        fail;
    }
    return boxed;
};
val made = try build();
free(made);
```

On the normal exit, `return boxed` moves the box out, and then the `defer` frees a moved name.

#### EX3. Only a function with `!` can fail [R47]

1. `fail;` and `try` need a function declared with `!`, or the program body (type rule).
2. A call of a function declared with `!` needs `try`. `try` needs such a call (type rule).
3. A closure cannot fail (type rule).
4. `try` cannot stand inside an index of a place (type rule).

```matcha
// Accepted.
item check(): unit ! = {
    fail;
};
try check();
```

```matcha
// Rejected on line 3: EX3 (checker type R47).
item check(): unit = {
    fail;
};
```

#### EX4. A failing call already owns its `^` arguments [R48, slice 11 decision 1]

1. A value passed with `^` moves into the call, also when the call fails. The callee consumes it on its own paths.
2. The checker adds an error edge right after the call under each `try`. On that edge, the statement is evaluated up to and including the failing call: earlier operands and the call's arguments count, later operands do not.
3. So an `errdefer free(b)` before `try f(^b)` frees a moved name (MV2).

```matcha
// Accepted.
explicit frees;
item step(^boxed: Box<int>): unit ! = {
    free(boxed);
};
item run(): unit ! = {
    var mine = Box(1);
    try step(^mine);
};
```

```matcha
// Rejected on line 8: EX4 (checker R4).
explicit frees;
item step(^boxed: Box<int>): unit ! = {
    free(boxed);
};
item run(): unit ! = {
    var mine = Box(1);
    errdefer free(mine);
    try step(^mine);
};
```

### 3.14 Unions and `match`

#### UN1. Each case is a place of its own [R49]

1. `item Shape = union { Circle: int, Spot: *int };` declares a union with one payload type per case.
2. A union with a moving case must be a `moving union` (type rule).
3. `Shape.Circle(5)` builds a value of the case `Circle`. It moves its payload. The payload must have the case's type (type rule).
4. The payload of a case is the place `u.Case`. Two cases are disjoint places. Only a write to the whole union changes the case, and that overlaps every case.
5. Source code cannot name `u.Case`, and a structure literal cannot build a union (type rules). Only `match` reaches a payload.
6. A union that owns memory is an owner (OW1, OW2).

```matcha
// Accepted.
item Shape = union {
    Circle: int,
    Spot: *int
};
var a = 1;
var shape = Shape.Spot(*a);
shape = Shape.Circle(5);
a = 2;
val copy = shape;
```

```matcha
// Rejected on line 7: UN1 (checker type R49).
item Shape = union {
    Circle: int,
    Spot: *int
};
var shape = Shape.Circle(5);
val radius = shape.Circle;
```

#### UN2. A `match` binding borrows the payload [R50]

1. `match place` borrows the payload of each case with `*`. `match &place` borrows with `&`, which needs a writable place (RF2).
2. The binding of each arm is that reference. It keeps the union in use like any reference.
3. So the union cannot be assigned, moved or freed while a binding is in use.
4. Each case has exactly one arm. The binding is visible only in its arm (type rules). Each arm body is a block.
5. The checker treats every arm as possible.

```matcha
// Accepted.
item Shape = union {
    Circle: int,
    Spot: *int
};
var shape = Shape.Circle(5);
match &shape {
    Circle(radius) => {
        radius.* = 6;
    }
    Spot(spot) => {
        val seen = spot.*.*;
    }
}
```

```matcha
// Rejected on line 9: UN2 (checker R8).
item Shape = union {
    Circle: int,
    Spot: *int
};
var shape = Shape.Circle(5);
match shape {
    Circle(radius) => {
        shape = Shape.Circle(6);
        val seen = radius.*;
    }
    Spot(spot) => {
        val seen2 = spot.*.*;
    }
}
```

### 3.15 Recursive structures

#### RC1. A recursive type gets summary places [R54]

1. A structure or union may refer to itself through a reference, a `Box` or a `List`. A type cannot contain itself inline (type rule).
2. Every path has one finite name. A `*` step that enters a type that already occurs earlier on the path becomes the summary `**`. Example: `node.*.next.Next.**` stands for the second node behind `node` and every node behind it.
3. A `box` or `_` step that enters an inline-recursive type becomes the summary `box**` or `_**` at once. Example: every fork of a tree in `tree` is `tree.Branch.box**`.
4. A summary place stands for many values. So a store into it, or into a place inside it, is weak (PL3).
5. A summary overlaps everything it stands for. A value read from a place inside an inline summary holds the references of the whole summary.
6. `**` follows references, so a place inside it is not inside the value of the place before it. `box**` and `_**` stay inside the value, like `box` and `_`.

```matcha
// Accepted.
item Tree = moving union {
    Leaf: *int,
    Branch: Box<Fork>
};
item Fork = moving structure {
    left: Tree;
    right: Tree;
};
var a = 1;
var b = 2;
val deep = Tree.Branch(Box(Fork { left = Tree.Leaf(*b), right = Tree.Leaf(*a) }));
val tree = Tree.Branch(Box(Fork { left = Tree.Leaf(*a), right = deep }));
val moved = tree;
b = 3;
```

```matcha
// Rejected on line 14: RC1 (checker R8).
item Tree = moving union {
    Leaf: *int,
    Branch: Box<Fork>
};
item Fork = moving structure {
    left: Tree;
    right: Tree;
};
var a = 1;
var b = 2;
val deep = Tree.Branch(Box(Fork { left = Tree.Leaf(*b), right = Tree.Leaf(*a) }));
val tree = Tree.Branch(Box(Fork { left = Tree.Leaf(*a), right = deep }));
b = 3;
val moved = tree;
```

The reference to `b` sits two levels deep, in the summary `tree.Branch.box**`. Moving `tree` reads it.

#### RC2. A chain of references is reached with `.*.*` [R55, R54]

1. On a recursive structure, `-> node.*.*` means every node that the references inside `node.*` reach, transitively (FN4).
2. In a callee, `node.*` and the summary `node.*.next.Next.**` are disjoint places, as two parameters are.

```matcha
// Accepted.
item Node = structure {
    value: int;
    next: Link;
};
item Link = union {
    End: int,
    Next: *Node
};
item last(node: *Node): *Node -> node.*, node.*.* = {
    var current = node;
    match node.*.next {
        End(stop) => {
        }
        Next(following) => {
            current = following.*;
        }
    }
    return current;
};
var tail = Node { value = 2, next = Link.End(0) };
var head = Node { value = 1, next = Link.Next(*tail) };
val found = last(*head);
val v = found.*.value;
tail.value = 5;
```

```matcha
// Rejected on line 24: RC2 (checker R8).
item Node = structure {
    value: int;
    next: Link;
};
item Link = union {
    End: int,
    Next: *Node
};
item last(node: *Node): *Node -> node.*, node.*.* = {
    var current = node;
    match node.*.next {
        End(stop) => {
        }
        Next(following) => {
            current = following.*;
        }
    }
    return current;
};
var tail = Node { value = 2, next = Link.End(0) };
var head = Node { value = 1, next = Link.Next(*tail) };
val found = last(*head);
tail.value = 5;
val v = found.*.value;
```

## 4. Type rules at a glance

Some rules are checked by the type pass, before the reference checker runs. They need types only, no flow. The prototype reports them with the rule `type`.

| Rule | Type rule |
|---|---|
| MV1 | A structure with a moving field is a `moving structure`. |
| MV4 | A by-value parameter of a moving type needs `^`, and so does its argument. |
| FN2 | Every reference in a result needs an arrow. An arrow starts at a parameter and follows a reference. |
| FN5 | Only a write reference parameter has arrows. |
| CL2 | A closure goes only into a place whose type allows what it writes and owns. |
| CL3 | A `*` parameter of a function type takes no closure that writes. |
| GN1 | A `Copyable` type parameter takes no moving type. |
| OW3 | `free` takes no value with a `File`. `close` takes a `File`. |
| OW5 | A `File` is no field, payload, box value, `^` capture or type argument. |
| OW6 | `drain` takes a name of a list type. |
| AR1 | A value in an arena owns nothing. |
| AR2 | `new a.*` needs an arena parameter behind a reference, and a result that is one reference. |
| EX1 | Every `return` gives the result type. `return` stands only in a function or closure body. |
| EX3 | `fail` and `try` need `!`. A call of a `!` function needs `try`. A closure cannot fail. |
| UN1 | A union with a moving case is a `moving union`. Only `match` reaches a payload. |
| UN2 | One arm per case. The binding is visible in its arm only. |
| RC1 | A type cannot contain itself inline. |

## 5. How the checker works

This section is for the builders of the real checker. It describes `checkProgram()` in `experiments/reference-checker/src/checker.ts`.

### 5.1 Units and the graph

1. The type pass `checkTypes()` (`src/types.ts`) runs first. It gives every name its type and applies the type rules of section 4.
2. The checker then checks each unit on its own: each function body, each closure body, and the program body.
3. `buildGraph()` turns a unit into a graph of nodes:
   - `statement`: one simple statement, such as a binding, an assignment, a call, `append`, `free` or `close`.
   - `junction`: a point where paths split or meet, for `if`, `while`, `for` and `match`.
   - `free`: the end of a scope. It lists the names that end there.
   - `drainBind`: one iteration of a `drain` loop moves an element into the binding.
   - `return`: evaluates the result and checks FN2.
   - `parameterCheck`: checks FN5 and the store part of CL4 at the end of a function or closure body.
   - `tryExit`: the error edge of one `try`. It evaluates the statement up to the failing call.
4. Deferred statements are copied to every end of their scope: the normal end and each exit (EX1, EX2).
5. A `for` loop gets a hidden holder `__for<id>` for its slice. Each iteration binds the element through it (HP4).
6. A function body starts with `createParameterState()`. Each reference that a parameter reaches gets a holder whose target is an unknown place, such as `point.*`. Owned parameters start as owners.

### 5.2 The state

The state before each node has three parts:

1. `holders`: for each holder path, its targets, its loans and its parents.
2. `consumed`: the names that may be moved on some path (MV2).
3. `owners`: the names that may still own a value that must be consumed (OW1).

### 5.3 The passes

1. **Fixpoint.** A worklist runs each node in mode `propagate` and computes the state after it. Where paths meet, the states merge: targets, loans, parents, consumed names and owners are each the union. The pass repeats until no state changes.
2. **Record.** Each node runs again in mode `record`. It lists every holder and place it reads, in evaluation order. That includes reads through references (US1) and everything a call reaches (FN6).
3. **Liveness.** A backward pass computes, for each node, which holders some later path reads (US1). A node that replaces a path for sure ends the liveness of that path. Only a binding, an assignment to a path without `.*`, and the binding of a `drain` iteration do that.
4. **Check.** Each node runs a third time in mode `check`, in line order. The holders in use are those live after the node and those read later in the same node. The temporaries of values under construction are in use too (US3). The checker closes this set under US2. Each access then tests the loans of every holder in use, except the holders it goes through and their parents (LK3). A `free` node tests SC1 and OW1.
5. **Result.** The first error ends the check. The prototype reports one rule, one line and one message.

### 5.4 What a MIR must give the checker

The real checker needs these facts from the MIR:

1. **Basic blocks with edges** for branches, loops, `match` arms, and early exits.
2. **Error edges in the middle of a statement**, right after each call under `try` (EX4).
3. **Places as paths:** a local, then projections for fields, `*`, the value in a box, list elements, union cases and arena cells. Each place needs its type.
4. **Evaluation order within a statement.** Reads later in the same statement count (US1).
5. **Temporaries** for values under construction and for call arguments, which stay alive until the call returns (US3, FN7).
6. **Explicit borrows, copies and moves.** A move must be marked as a move, because it is a write (LK1).
7. **Scope ends** that list the names ending there, with the deferred statements expanded on each path (SC1, OW4, EX1).
8. **Ids for sites:** each `create` site and each call site, for arena cells (AR1, AR2).
9. **Signatures:** arrows, `^`, `!`, and the inferred type arguments at each call (FN, GN).
10. **Closures as separate bodies,** with the list of captured paths and their modes. Closure creation is an aggregate of borrows (CL1).
11. **Source spans** on each statement, and the next use of each holder, for the second span of a diagnostic ("still in use here").

## 6. Known strictness

The checker rejects these correct programs. Each one is safe at run time. Each one comes from FINDINGS.md or RULES.md.

#### K1. A direct borrow locks the name it went through [LK4, R52 and R53 "Left out"]

The same borrow through a call is accepted (FN7). Rust accepts this program, because it tracks the paths `keeper.*.count` and `keeper.*.total` apart.

```matcha
// Rejected on line 9: LK4 (checker R9).
item Stock = structure {
    count: int;
    total: int;
};
var depot = Stock { count = 1, total = 2 };
val keeper = &depot;
val held = &keeper.*.count;
keeper.*.total = 5;
held.* = 3;
```

#### K2. A `for` binding kept after the loop [HP4, LK4]

The binding borrows through the hidden holder of the loop, so it also locks that holder. The hidden holder ends with the loop, so a binding kept after the loop is rejected. The element itself is still valid.

```matcha
// Rejected on line 8: SC1 (checker R10).
var numbers = List(1, 2);
var zero = 0;
var kept = *zero;
for number in items(numbers) {
    kept = number;
}
val v = kept.*;
```

#### K3. Borrowing an arena twice [AR1, AR2]

A second borrow of the whole arena overlaps every cell, also the cell of the first result. With read results, `make(*arena)` twice is accepted (AR2). With write results, it is rejected.

```matcha
// Rejected on line 11: AR2 (checker R9).
item Point = structure {
    x: int;
    y: int;
};
item make(cells: *Arena): &Point -> new cells.* = {
    return createMutable(cells.*, Point { x = 1, y = 2 });
};
val arena = Arena();
val first = make(*arena);
val second = make(*arena);
first.*.x = second.*.x;
```

#### K4. Disjoint places inside a box overlap, and so do the forks of a tree [HP1, RC1]

1. An access inside a box is also an access to the box itself (HP1). The box path is a prefix of every place inside it.
2. So two disjoint fields of a boxed value conflict when one access writes or one loan is unique. This holds for any box, also without recursion.
3. RULES.md names a second cause for trees: all forks inside boxes are the summary `box**`, so their left and right subtrees are one place. In the prototype, the box access of point 1 already rejects these programs. Behind a reference, LK4 rejects them too.
4. A fork in a local is precise: `&fork.left` and `*fork.right` are accepted.

```matcha
// Rejected on line 8: HP1 (checker R9).
item Pair = structure {
    left: int;
    right: int;
};
var boxedPair = Box(Pair { left = 1, right = 2 });
val left = &boxedPair.*.left;
val right = *boxedPair.*.right;
val keep = left;
```

```matcha
// Rejected on line 12: RC1 (checker R9).
item Tree = moving union {
    Leaf: int,
    Branch: Box<Fork>
};
item Fork = moving structure {
    left: Tree;
    right: Tree;
};
var boxedFork = Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) });
val left = &boxedFork.*.left;
val right = *boxedFork.*.right;
val keep = left;
```

```matcha
// Accepted.
item Tree = moving union {
    Leaf: int,
    Branch: Box<Fork>
};
item Fork = moving structure {
    left: Tree;
    right: Tree;
};
var fork = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };
val left = &fork.left;
val right = *fork.right;
val keep = left;
```

#### K5. Moving a box while a reference into its value is in use [HP1]

The value stays at its heap address, so the reference stays valid. The checker rejects the move anyway, because the new owner could free the box. Rust does the same.

```matcha
// Rejected on line 4: HP1 (checker R8).
var boxed = Box(1);
val inside = *boxed.*;
val moved = boxed;
val v = inside.*;
```

#### K6. Two elements of one list [HP2, LK4]

Two write references to two different elements are rejected. Two causes apply: all elements are the one place `l._` (HP2), and each borrow through the slice locks the slice (LK4). Library functions with unsafe code inside, such as a split, can cover these cases.

```matcha
// Rejected on line 5: LK4 (checker R9).
var numbers = List(1, 2);
val writer = mutableItems(numbers);
val first = &writer[0];
val second = &writer[1];
first.* = second.*;
```

#### K7. One `create` site in a loop is one place [AR1, R51]

Values that one `create` site makes in different iterations are one place. So they conflict, although they are different cells.

```matcha
// Rejected on line 7: AR1 (checker R9).
val arena = Arena();
var zero = 0;
var previous = &zero;
while ? {
    val current = createMutable(arena, 1);
    previous.* = current.*;
    previous = current;
}
```

#### K8. Leaving a `drain` loop early [OW6, EX1]

The elements that the loop did not reach are never consumed in the code. At run time the loop frees them, so nothing leaks.

```matcha
// Rejected on line 7: EX1 (checker R37).
explicit frees;
item firstValue(^boxes: List<Box<int>>): int = {
    for boxed in drain(boxes) {
        val v = boxed.*;
        free(boxed);
        return v;
    }
    return 0;
};
```

#### K9. A copy of a reference counts as a read [US1]

Copying a reference counts as a read of its value, also when the copy is never followed. At run time nothing is read. Rust behaves the same way.

```matcha
// Rejected on line 4: US1 (checker R8).
var x = 1;
val reader = *x;
x = 2;
val copy = reader;
```

#### K10. References that a callee stores into an arena get unique loans [AR3]

The stored references may be write references, so the hidden holder `<arena>.#refs` has unique loans. A read reference stored there still blocks reads of its target.

```matcha
// Rejected on line 11: AR3 (checker R9).
item Link = structure {
    target: *int;
};
item remember(cells: &Arena -> value.*, value: *int): *Link -> new cells.* = {
    return create(cells.*, Link { target = value });
};
var arena = Arena();
var a = 1;
val link = remember(&arena, *a);
val copy = a;
val v = link.*.target.*;
```

#### Other known strictness

1. A moved write reference that is used again (MV2) is safe at run time, because both names hold the same pointer. This is discipline, by design.
2. A plain arena arrow `-> a.*` stands for the whole arena. Two results of such a function conflict.
3. A call result keeps every holder its arguments were reached through, also those beyond the named field (FN7). Dropping that may be sound, but it is untested.
4. A program that declares a broken function is rejected, even if it never calls it.
5. A `*Arena` parameter cannot take arrows (FN5). A callee with `*Arena` cannot store references to outside places into the arena.
6. A call of a name that holds a write reference to a writing closure counts as a write to that name. The interpreter counts it as a read.

## 7. Stages

This table maps each rule group to the stage of `compiler-plan.md` where it arrives. Stage 1 has no references, so it has no reference rules.

| Rule group | Rules | Prototype slices | Stage |
|---|---|---|---|
| Syntax and types of references | the types `*T`, `&T`, and `*x`, `&x`, `.*` | 1 | 2. References |
| Places and overlap | PL1, PL2 | 1, 3 | 3. The checker, first part |
| References and write capability | RF1, RF2 | 1, 2, 3 | 3 |
| Copies and moves | MV1 to MV3 | 1, 3 | 3 |
| In use | US1 to US3 | 1, 2, 3 | 3 |
| Read and write locks | LK1 to LK4 | 1, 3 | 3 |
| Scopes and frees | SC1, SC2 | 1, 2 | 3 |
| Functions, arrows and calls | FN1 to FN7, MV4 | 4, 14 | 4. Functions with arrows |
| Recursion | FN1 | 13 | 4 (needs nothing beyond FN1, although the plan lists slice 13 in stage 6) |
| Weak stores into summary places | PL3 | 6, 10 | 5. Heap memory (the first summary place is `l._`) |
| Heap values | HP1 to HP5 | 5, 6 | 5 |
| Explicit frees and resources | OW1 to OW7 | 9 | 5 |
| Arenas and `new` arrows | AR1 to AR3 | 10 | 5 |
| Exits, errors and `errdefer` | EX1 to EX4 | 11 | 6. Errors, unions and recursion |
| Unions and `match` | UN1, UN2 | 12 | 6 |
| Recursive structures | RC1, RC2, FN4 transitive part | 16 | 6 |
| Closures | CL1 to CL5 | 7, 15 | 7. Closures and generics |
| Generics | GN1, GN2 | 8 | 7 |

Two notes for the stages:

1. Stage 5 makes memory explicit from the start. The prototype also has an automatic mode, where only files are owners. The real compiler may need only explicit mode. Then OW1 applies to all owners from stage 5 on.
2. FN4 says what `.*` at the end of an arrow means on a structure. Stage 4 needs it for non-recursive structures. Stage 6 adds the summaries that keep it finite on recursive types.

## 8. Index of old rule numbers

This table maps each rule of RULES.md to the rules here that state its current version.

| Old rules | Rules here |
|---|---|
| R1, R10 | SC1 |
| R2 | RF2, LK4 |
| R3 | MV1 to MV4, LK1 |
| R4 | MV2 |
| R5 | RF1 |
| R6 | US1, US2 |
| R7 | US2 |
| R8 | LK1 |
| R9 | LK2, LK3 |
| R11 | RF1, PL3 |
| R12 | PL1 |
| R13 | PL2 |
| R14 | RF1 |
| R15 | US1 |
| R16 | MV2 |
| R17 | SC2 |
| R18 | MV1, MV3 |
| R19 | US3 |
| R20 | RF2 |
| R21 | FN1, FN2 |
| R22 | FN5, AR3 |
| R23 | FN6 |
| R24 | FN3 |
| R25 to R27 | HP1 |
| R28 | HP2, HP3, PL3 |
| R29 | HP4 |
| R30 | HP5 |
| R31 | CL1, CL2 (the name rule is replaced by R53) |
| R32 | CL3 |
| R33 | CL4 |
| R34 | CL5 |
| R35 | GN1 |
| R36 | GN2, FN4 |
| R37 | OW1 |
| R38 | OW2, CL4 |
| R39 | OW3, OW4 |
| R40 | OW5 |
| R41 | OW6 |
| R42 | OW7 |
| R43 | AR1, PL3 |
| R44 | AR2 |
| R45 | EX1 |
| R46 | EX2, OW4 |
| R47 | EX3 |
| R48 | EX4 |
| R49 | UN1, MV1 |
| R50 | UN2 |
| R51 | FN1, AR2 |
| R52 | FN7, US3, LK4 |
| R53 | CL1 |
| R54 | RC1, PL3 |
| R55 | FN4, RC2, GN2 |
