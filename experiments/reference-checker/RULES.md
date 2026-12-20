# Rules

The rules come from `docs/feature-designs/value-semantics/learning-matcha-systems-draft2.mt`. Each check in the checker names the rule it applies. A later slice adds rules. It never renumbers them.

## Slice 1: locals, references, and blocks

### The language of slice 1

1. Types: `int`, `*T` (read reference), and `&T` (write reference). `T` can be a reference type, so `**int` is valid.
2. Statements:
   - `val name = expression;` binds a value that never changes.
   - `var name = expression;` binds a place that can change.
   - `name = expression;` assigns a new value to a `var`.
   - `place.* = expression;` writes through a `&` reference.
   - `{ statements }` is a block.
3. Expressions: an integer literal, `a + b`, a place, `*place`, and `&place`.
4. Places: a name, or `place.*`.

### Rules

- **R1. Scope.** A local is freed at the end of the block that declares it.
- **R2. Write capability.** `&place` needs a place that can be written: a `var`, or `reference.*` where `reference` is a `&` reference. `place.* = expression` needs `place` to hold a `&` reference. Every reference on the path must be a `&` reference, so `&p.*.*` is an error when `p` is a `*` reference.
- **R3. Copy and move.** An assignment or binding copies an `int` and a `*` reference. It moves a `&` reference, and the source is consumed. A `&` reference cannot be moved out of a place behind a reference, such as `p.*`.
- **R4. Use after move.** A consumed name cannot be used again, unless an assignment gives it a new value first.
- **R5. Arrows.** `*place` and `&place` create a reference with an arrow into `place`. A copy of a reference takes over the arrow of its source. It does not point at the source.
- **R6. In use.** A reference is in use from its creation to the last read of its value. Reads count in evaluation order, also later in the same statement, and also through references created later, as in `second.*.*` where `second = *first`.
- **R7. Chains.** A reference in use keeps every place in use that it can reach through arrows.
- **R8. Read lock.** While a `*` reference into a place is in use, the place cannot be written, borrowed with `&`, moved, or freed. A move counts as a write.
- **R9. Write lock.** While a `&` reference into a place is in use, the place cannot be used through any other name: not read, written, borrowed, or freed.
- **R10. Free.** A place cannot be freed while a reference into it is in use. The error is reported at the later use of the reference.
- **R11. Reassignment.** An assignment to a `var` that holds a reference replaces its arrow.
- **R12. Overlap.** Two places overlap if one is the other, or one is reached from the other with `.*`. A lock on a place also covers the places that overlap it.
- **R13. Writing through a path.** A write through `p.*`, or `&p.*`, counts as a write to `p` too. A read through `p.*` counts as a read of `p`. Otherwise a reader of `p` could see the value behind `p` change.

## Slice 2: branches and loops

### The language of slice 2

1. `if ? { statements } else { statements }`, where `else` is optional.
2. `while ? { statements }`.
3. `?` is an unknown condition. Values never matter to the reference rules, so the checker treats every path as possible.
4. Each branch body and each loop iteration is a block for R1.

### Rules

- **R14. Merging paths.** After a branch, a reference may point at every target it has on any path that reaches this point. A lock applies to all of them.
- **R15. Loops.** A loop body may run zero or more times. A value read in a later iteration is in use at the end of the current one.
- **R16. Maybe moved.** A name that is moved on some path counts as moved afterwards (R4), until every path assigns it again. A move inside a loop body is a second move in the next iteration.
- **R17. Loop locals.** A name declared in a loop body is freed at the end of every iteration (R1). A reference into it cannot be used after the loop or in the next iteration (R10).

## Slice 3: structures and fields

### The language of slice 3

1. `item Point = structure { x: int; y: int; };` declares a plain structure. `item Lever = moving structure { handle: &int; spare: int; };` declares a moving one.
2. A literal names every field once: `Point { x = 1, y = 2 }`.
3. Places can name fields: `line.from.x`, also after `.*`: `r.*.x`.
4. Fields are inline. A field place adds no access and follows no reference.

### Rules

- **R12, now with fields.** A place is a path, such as `line.from`. A lock on a path covers every longer path that starts with it, and every shorter path that it starts with. A lock on `line.from` does not cover `line.to`.
- **R18. Moving structures.** A structure that holds a `&` reference, or another moving structure, must be declared `moving structure`. An assignment moves it (R3), and a move counts as a write (R8). A moving value cannot be moved out of a field or out of a place behind a reference.
- **R19. Values under construction.** References inside a value that is still being built belong to no name yet. They are in use until the end of the statement. So `Lever { handle = &target, spare = target }` reads `target` while a write reference into it exists, and `lever = Lever { handle = &lever.spare, spare = 2 }` writes `lever` while a reference into it exists.
- **R20. Frozen fields.** A field of a `val` cannot be assigned or borrowed with `&`, unless it is reached through a `&` reference.

## Slice 4: functions with arrows

### The language of slice 4

1. `item getX(point: *Point): *int -> point.*.x = { return *point.*.x; };` declares a function. The body ends with an optional `return`.
2. A result arrow says where the result may point: `-> first.*, second.*`, or one field at a time: `Pair { start -> first.*, end -> second.* }`.
3. A parameter arrow says where the place behind a write reference parameter may point after the call: `selection: &Selection { target -> point.* }`, or `list: &List -> item.*`.
4. `^lever: Lever` takes ownership of a moving value. The call writes `^place` too.
5. A call is an expression: `getX(*cursor)`. A call whose result is `unit` can stand alone: `select(&chosen, *right);`.
6. An arrow path is written like code, and `.*` follows a reference. `.*` on a structure at the end of a path means: wherever the references inside it point.

### Rules

- **R21. Result arrows.** Every reference in a function's result needs an arrow. At `return`, every reference in the result must point within a place that an arrow names. A function cannot return a reference to a local or to a by-value parameter, because no arrow can name those.
- **R22. Parameter arrows.** After the function, every reference behind a write reference parameter must point where it pointed before, or within a place that the parameter's arrows name. At the call, the arrows add targets to the caller's place. They never replace the old targets, because the body may store on some paths only.
- **R23. Calls read their arguments.** A call may read every value that its arguments reach, so it counts as a use of all of them (R6).
- **R24. Arrows mean "into".** A reference may point anywhere within the place that an arrow names. When it is followed, the target narrows to the places inside it that have the referenced type.
- **R3, for parameters.** A by-value parameter of a moving structure needs `^`. A `&` parameter takes a write reference, which the call moves (R4). To keep the write reference, pass a reborrow: `moveRight(&writer.*)`.

## Slice 5: heap values with `Box`

### The language of slice 5

1. `Box<T>` owns one value on the heap. In Matcha, `Box` is library code with unsafe code inside. The prototype builds it in, because the rules for its users are the same.
2. `Box(value)` allocates. `b.*` is the value that the box owns. `*b.*` borrows it, and `b.*.x = 1` writes it.
3. A box is moving (R3). A structure with a box field must be a `moving structure` (R18). A by-value parameter of a box type needs `^`.

### Rules

- **R25. The value in a box belongs to the box.** The checker treats `b.*` as an inline part of `b`, like a field. So freeing `b` frees its value (R10), and moving or assigning `b` is a write that overlaps every reference into its value (R8, R9).
- **R26. Writable boxes.** The value in a box can be written exactly when the box can: through a `var`, or behind a write reference.
- **R27. Assignment drops the old value.** Assigning a new box to `b` drops the old one. This needs no rule of its own: the assignment is a write to `b`, and R8 and R9 already reject it while a reference into the old value is in use.

## Slice 6: lists, slices and loops over them

### The language of slice 6

1. `List<T>` owns a growable buffer. In Matcha it is library code, like `Box`. `List(a, b)` builds one. A list is moving.
2. `items(list)` borrows the elements as a read slice `[]T`, and `mutableItems(list)` as a write slice `[&]T`. A read slice copies, and a write slice moves, like `*T` and `&T`.
3. `slice[i]` names one element. An index needs a slice. A list has no index of its own, because it is library code.
4. `append(list, value)` grows a list.
5. `for x in slice { }` binds a reference to each element: `*T` from `[]T`, `&T` from `[&]T`.
6. In an arrow, `values[_]` follows a slice to its elements, like `.*` follows a reference.

### Rules

- **R28. One place for all elements.** The checker cannot tell indexes apart, so every element of list `l` is the one inline place `l._`. A slice of `l` is a holder whose target is `l._`.
- **R29. Loops keep their slice in use.** A `for` loop holds its slice for the whole loop, and every iteration borrows an element through it. So the list is locked for every iteration, and code in the body cannot grow it.
- **R30. Growing is a write to the whole list.** `append` may move the buffer, so it is a write to the list. R8 and R9 then reject it while any slice, element reference or loop over the list is in use.

## Slice 7: closures

### The language of slice 7

1. `(n: int) => expression` or `(n: int) => { statements return expression; }` creates a closure. `[^name]` in front moves an outer value in.
2. A function type is written `(int) => unit`. A parameter's sign says what the function may do with a closure: `action: *(int) => int` calls closures that only read, and `action: &(int) => unit` also calls closures that write.
3. A call of a variable of function type, or of a reference to one, calls the closure: `addToTotal(5)`, `action(1)`.

### Rules

- **R31. Inferred captures.** A closure captures every outer name it uses. It captures with `&` a name it writes, and with `*` a name it only reads. Creating the closure borrows each capture once, like `*name` or `&name`, and the closure holds those loans until its last use. A closure that writes a capture moves on assignment, and so does one that owns moved values.
- **R32. Calls need the right access.** Calling a closure that writes its captures is a write to the closure: it needs a `var`, or a write reference. A `*` parameter of a function type cannot take such a closure.
- **R33. Closure bodies.** A closure body is checked like a function body. Its captures stand for places outside, like parameters. Its result may point into its captures. It cannot store a new reference into a captured place, because a closure type has no arrows to say so. It cannot move a captured value out.
- **R34. Calls through closures.** A call reads every value the captures reach (R23), and its result points into the closure and into everything the captures reach.

### Left out

- Arrows in function types, such as `(point: *Point) => unit { -> point.* }`. Without them, R33 forbids storing new references into captured places.
- Closures that can be called once, such as `^() => unit`. R33 forbids moving a captured value out instead.

## Slice 8: generic functions

### The language of slice 8

1. `item first<T: Copyable>(items: []T): T -> items[_].* = { return items[0]; };` declares a generic function. `T: Copyable` is the only constraint.
2. A call infers `T` from the arguments: `first(items(points))`.

### Rules

- **R35. Type parameters.** A generic function is checked once, with `T` unknown. A value of an unmarked `T` may only be moved. `T: Copyable` allows copies, and a call that gives it a moving type is an error. A value of `T` may hold references, so every result of type `T` needs an arrow.
- **R36. Arrows on type parameters.** `.*` on a value of `T` means wherever its references point: the target of a reference, the targets of a structure's references, the targets of the references inside a box, and nothing for a value without references. The declared signature decides this meaning, whatever type `T` has at a call. At a call, the checker resolves the arrows with the type that the call gives `T`.
