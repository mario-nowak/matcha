# Rules

**History (2026-12-22).** The checker follows `docs/feature-designs/value-semantics/path-model.md` now. This file lists the rules of the old checker. Only the rules that the type pass reports, such as R47, are still in the code.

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

## Slice 9: explicit frees and files

### The language of slice 9

1. `explicit frees;` as the first line turns on explicit mode. Without it, memory is freed automatically, as in slices 1 to 8.
2. `File` is a type. `open()` gives an open file. `size(place)` reads a file. `close(f);` closes the file in the name `f`.
3. `free(x);` frees all memory that the name `x` owns, recursively.
4. `defer free(x);` and `defer close(x);` run the statement at the end of the enclosing block, function body, closure body or program body.
5. `for x in drain(l) { }` moves the list out of `l`, then moves each element into `x`.
6. `replace(&place, value)` writes `value` into `place` and gives back the old value.
7. A `replace`, `create`, `open`, `Arena` or `size` expression can stand alone as a statement, like a call.

### Rules

- **R37. Consumption.** An owner must be consumed on every path before its scope ends: moved, freed, closed or drained. A value that contains a `File` is an owner in both modes. In explicit mode, a value that owns memory is an owner too: `Box`, `List`, `Arena`, a closure that owns moved values, a structure with such a field, and a value of an unmarked type parameter. The rule applies to locals at the end of their block, to loop bindings at the end of each iteration, to locals and owned parameters at the end of a function or closure body, and to top-level names at the end of the program. An expression statement cannot drop an owner.
- **R38. No silent drop.** An assignment cannot overwrite an owner. A name is an owner if it may still own its value on some path. Any other place is an owner if its type is an owner type. `replace` is the way to overwrite one.
- **R39. Free and close.** `free(x)` needs a name whose value contains no `File`. `close(f)` needs a `File`. Both consume the name like a move, and a move is a write (R3, R8). Deferred statements run at the end of the enclosing scope, before its names end, in reverse order. In a function body, they run after the return value is evaluated.
- **R40. Files.** A `File` can be a local, a parameter, a result, an element of a list, or the target of a reference or slice. It cannot be a structure field, sit inside a `Box`, be captured with `^`, or be a type argument.
- **R41. Drain.** `for x in drain(l)` moves `l`, which must be a name of a list type. Each iteration moves one element into `x`, which must be consumed by the end of the iteration (R37).
- **R42. Replace.** `replace(&place, value)` needs a writable place (R2). It is a write to the place (R8, R9). The receiver owns the old value.
- **R4, again.** An assignment to a moved name gives it a new value, so it is no error. Until this slice, the checker rejected it.

### Decisions

1. A type rule is reported with the rule `type`, and its message starts with the rule number, as in earlier slices.
2. A closure parameter is passed by value without `^`, so the closure body owns it (R37). A capture is not owned by the body.
3. `free`, `close` or `drain` of a captured name inside a closure body is a move of a capture, so it is rejected with R3, like `val x = capture;`.
4. `free` of a reference or an `int` is allowed. It consumes the name and frees nothing.
5. The hidden list of a `drain` loop is not an owner. Its elements were moved out, and the loop frees its buffer.

## Slice 10: arenas

### The language of slice 10

1. `Arena` is a type. `Arena()` gives a new, empty arena.
2. `create(a, v)` moves `v` into a new cell of the arena and gives a `*T` to it. `createMutable(a, v)` gives a `&T`. `a` is a place of type `Arena`, such as `a` or `r.*`.
3. The cells live on the heap. Moving the arena moves only its handle.
4. A result arrow can say `-> new a.*`: the result points at a new cell in the arena.

### Rules

- **R43. Arena values are borrows.** `create` moves `v` into the new place `a.#<id>`, named after the site of the `create`. One site in a loop gives one place for all iterations. `v` must own nothing (type rule). A store into a place in an arena merges with what is there (a weak update). `create` reads only the allocation state `a.#alloc`, so it does not conflict with references into the arena's values. Freeing, moving, writing or borrowing the whole arena overlaps every place in it. In automatic mode, an arena is freed at the end of its scope. In explicit mode, it must be freed (R37).
- **R44. `new` arrows.** `-> new a.*` needs `a` to be a `*Arena` or `&Arena` parameter, and the result to be one reference (type rule). In the body, the result may only point into the places that this body created in the arena: `a.*.#<id>`, and `a.*.#c<id>` from a call with a `new` arrow. At the call, the result points at the new place `<arena>.#c<call id>`, which overlaps nothing else in the arena. A plain arrow `-> a.*` resolves to the whole arena.

### Decisions

1. A whole arena also stands for any one of its cells. A reference from a plain arrow `-> a.*` points at the whole arena. A field of the whole arena is the whole arena again, so an access through it overlaps every cell.
2. A store into a place that stands for several values is a weak update. That covers places in an arena, a whole arena that stands for a cell, and the elements `l._` of a list. Until this slice, a store into `l._` replaced the old references there, which was a hole: `s[0] = *y` dropped the target of `s[1]`.
3. A callee may store references into the cells of an arena behind a parameter. A reference into the same arena needs no arrow. Any other reference needs an arrow on a `&Arena` parameter (R22). At the call, these targets go to the hidden holder `<arena>.#refs`. Its loans are write loans, because the stored references may be write references.
4. A reference in a cell of an arena points at what its holder records, plus the targets of `<arena>.#refs`. If a callee made the cell (`#c<id>`), it may also point into the arena itself. If the checker cannot name the cell, it may also point at any target of any reference in the arena.

### Left out

- A callee with a `*Arena` parameter cannot store references to places outside the arena into it. R22 allows arrows only on write reference parameters.
- The checker cannot tell two cells of one arena apart unless it named both. A reference from a plain arrow conflicts with every reference into the same arena.

## Slice 11: early exits and errors

### The language of slice 11

1. `return value;` and `return;` can stand anywhere in a function or closure body. The final `return` of a body is still its result.
2. `item step(^b: Box<int>, a: *Arena): *Point -> new a.* ! = { ... };` declares a function that can fail. `!` comes after the result and its arrows.
3. `fail;` leaves the function with an error. At the top level, it ends the program with an error.
4. `try call(...)` calls a function that can fail. If the call fails, the caller fails at this point too. If it succeeds, `try` gives the call's result. `try call(...);` can stand alone, like a call.
5. `errdefer free(x);` and `errdefer close(x);` run the statement only when the block is left through an error.

### Rules

- **R45. Exits.** `return`, `fail;` and a `try` whose call fails leave every enclosing block of the function, from the inner one to the outer one. Each block runs the deferred statements registered so far, then its names declared so far end. R10 and R37 apply there, and R22 applies at every exit, also an error exit. A `return` evaluates its value first, and R21 checks it there. A `try` in a loop or a branch is a possible exit at that point. A function with a result still ends with its final `return`, and every earlier `return` gives a value of the result type.
- **R46. `errdefer`.** An `errdefer` statement runs only on an exit through an error. A `defer` statement runs on every exit. At the normal end of a block, only `defer` runs.
- **R47. Failing (type rule).** `fail;` and `try` need a function declared with `!`, or the top level of the program. A call of a function declared with `!` needs `try`, and `try` needs such a call. A closure cannot fail.
- **R48. Arguments of a failing call.** A value passed with `^` is moved into the call, also when the call fails. The callee consumes it on its own paths. So an `errdefer free(b)` after `try f(^b)` frees a moved name (R4).

### Decisions

1. The checker adds an error edge right after the call under each `try`. On that edge, the statement is evaluated up to and including the failing call: earlier operands and the arguments of the call count, later operands do not. A `^` argument is moved on the edge (R48).
2. `try` cannot stand inside an index of a place (type rule R47). The checker models error edges only in the expressions that a statement evaluates.
3. A loop that is left early does not reach the rest of a drained list. The hidden list of a `drain` loop still owns those elements. So an exit from a `drain` loop over owner elements is rejected with R37. The buffer itself needs nothing: the loop frees it.
4. `return` at the top level of the program is a type error.
5. An `errdefer` in a closure or a function without `!` is allowed. It never runs.
6. The error for R37 on an exit is reported at the line of the exit. The error for a deferred statement on an exit, such as R4, is reported at the line of the deferred statement.

## Slice 12: unions and `match`

### The language of slice 12

1. `item Shape = union { Circle: int, Spot: *Point };` declares a union with one payload type for each case. `moving union` is the moving form. In the AST, a union is a `StructureDeclaration` with `union: true`, and each case is a field.
2. `Shape.Circle(5)` builds a union value of the case `Circle`. It moves its payload like any value.
3. Only one case is active. An assignment replaces the whole value and drops the old payload.
4. `match place { Circle(c) => { } Spot(s) => { } }` runs the arm of the active case. The binding is a `*T` reference to the payload. `match &place` binds `&T`.
5. `free(u)` frees the payload of the active case.

### Rules

- **R49. Unions.** A union with a moving case must be a `moving union` (type rule, like R18). `U.Case(v)` builds a union value, moves `v`, and needs `v` to have the case's type (type rule). The payload of a case is the place `u.Case`. Two cases are disjoint places, because only a write to the whole union changes the case, and that overlaps every case. Source code cannot name `u.Case` directly, and a structure literal cannot build a union (type rule). A union that owns memory is an owner for R37 and R38.
- **R50. `match`.** `match place` borrows the payload of each case with `*`, and `match &place` with `&`, which needs a writable place (R2). The binding of each arm is that reference. It keeps the union in use like any reference (R7, R8, R9), so the union cannot be assigned, moved or freed while a binding is in use. Each case has exactly one arm, and the binding is visible only in its arm (type rule). Each arm body is a block.

### Decisions

1. A union case cannot hold a `File` (R40, type rule). `match` gives only references to the payload, and `free` needs a value without a file, so no code could close such a file.
2. An arrow may name a case, as in `-> s.*.Spot.*`. An arrow is not a place in the code, and a case is a disjoint place.
3. The checker treats every arm as possible. It checks the borrow of each arm at the start of that arm.

## Slice 13: recursion

### The language of slice 13

A function may call itself. Nothing in the syntax changes.

### Rules

- **R51. Recursion.** The checker uses only the callee's signature at a call (R21 to R24), so recursion needs no rule of its own. A call site that runs many times, in a loop or through recursion, gets one fresh place for all its runs under a `new` arrow (R44). That is stricter than needed, but sound.

### Decisions

1. No change to the checker was needed. The type pass knows every function before it checks a body, so a body can call its own function.

## Slice 14: precise results of calls

### The language of slice 14

No new syntax. A call returns a reference, and the reference points where it points. Only the checker changes.

### Rules

- **R52. A call's result holds only what its arrows name.**
  - A borrow passed to a call ends when the call returns. That includes a reborrow such as `&keeper.*`.
  - Afterwards, the result keeps in use only the places that its arrows resolve to (R21, R24). It also keeps the holders it was reached through in use (R7), but it holds no lock on them.
  - References that the callee stored through parameter arrows (R22) follow the same rule. They belong to the places they were stored in, not to the result.
  - The call itself still reads everything the arguments reach (R23). The arguments still need their accesses until the call returns (R8, R9).
  - Example. `reserve(stock: &Stock, amount: int): &int -> stock.*.counts`, called as `val held = reserve(&keeper.*, 3);`, keeps `depot.counts` in use, but not `depot.total`. So `keeper.*.total = 5;` is allowed while `held` is still used. `keeper.*.counts` and `*keeper.*` are rejected (R9). `depot.total = 5;` is rejected too: `held` keeps `keeper` in use, and `keeper` is a write reference to all of `depot`.

### Decisions

1. The checker records the link from a result to a holder as a `keep` loan. A `keep` loan keeps the holder in use (R7), so the holder's own loans stay in use. It conflicts with no access and no free. So R13 still makes `keeper.*.total = 5` a write to `keeper`, but no loan on `keeper` conflicts with it.
2. The borrows of the arguments are held until the call returns, like a value under construction (R19). A later argument of the same call still conflicts with them. A later argument of an outer call does not: `pair(reserve(&keeper.*, 3), *keeper.*.total)` is accepted, and `pair(reserve(&keeper.*, 3), *keeper.*.count)` is rejected (R9).
3. The holders that a result keeps in use come from the whole argument that an arrow names, not only from the path to the named field. Holders that an arrow follows inside the argument's targets, such as `-> values[_].*`, are not kept, as before.
4. While the result is in use, a holder it was reached through can get a new value, be moved, or end with its block. The result does not point at the holder, so nothing breaks. A name that the holder was moved into still conflicts with the result's own loans.

### Why R52 is sound

1. After a call returns, a reference from the call survives in two ways only: in the result, or stored behind a write reference parameter. The parameters and locals of the callee end with the call, and an argument passed with `^` is consumed by the callee (R37). So no run-time reference is left of an argument borrow such as `&keeper.*`, and its loans can end. References that the caller still holds keep their own loans.
2. R21 checks in the body that every reference in the result points within a place that a result arrow names. R22 checks the same for every reference that the body stores behind a write reference parameter. The checker resolves those arrows with the targets of the arguments. So every surviving reference points within the targets of its holder, and the holder has a loan on each target with the kind of the reference (shared or unique).
3. These loans alone protect the targets. Every other access to an overlapping place conflicts with them (R8, R9, R12), unless it goes through the surviving reference itself or through a reference derived from it. A name that a reborrowed holder was moved or copied into still conflicts, because it is neither.
4. The holders on the path need no lock. The result points past them, and following the result reads only the result. A holder matters only through its own loans, for example `keeper` on all of `depot`, and those stay in use through the `keep` loan (R7). This is as strict as before for every access that does not go through the holder.
5. An access through the result does not conflict with the loans of a holder it was reached through, as before. That is right: the result was derived from that holder, so the holder's lock is against other names only.
6. A write reference passed by value, as in `put(&shelf, writer)`, is moved into the call (R3), so `writer` cannot be used again (R4). If the callee stores it behind `&shelf` with the arrow `-> value.*`, the holder `shelf.slot` gets a unique loan on the target of `writer`. The write lock moves from `writer` to `shelf.slot`, and no second write reference appears. A reborrow `&writer.*` instead keeps `writer`, but `shelf.slot` has a unique loan on the same target, so `writer.* = 5` is rejected while `shelf` is in use (R9).
7. A generic result of type `T`, where `T` is a reference at the call, gets the loan kind of the type that the call gives `T`. R36 resolves `.*` on `T` with the declared signature, so `pass(^writer)` with `T = &int` gives a unique loan on the target of `writer`. A value that the callee stores into a `&List<T>` gets the same kind of loan at `list._`.

### Left out

- A direct borrow such as `&keeper.*.count` still locks `keeper` with its own access kind. So `keeper.*.total = 5` is rejected while it is in use, although the same borrow through a call is allowed. R52 could apply to direct borrows too. Slice 18 does this (R57).
- A call through a closure is unchanged. Slice 15 changes closures.
- A result still keeps its holders in use. Without that, the case in `experiments/readability-test/reading-v2/answers.md` ("Found while building the programs") would be accepted: `first(items(planner.*.stops))` keeps `planner` in use, so `append(route.stops, *harbor)` is rejected while the result is used. Point 4 above suggests that this is sound too, but the prototype does not test it.

## Slice 15: closures capture places

### The language of slice 15

No new syntax. A closure captures the places it uses, not whole names.

1. `findCapturedPlaces` in `src/captures.ts` gives each captured path and its mode, such as `{ "counter.*": "write" }` for `(n: int) => { counter.* = counter.* + n; }`.
2. A path is a name followed by fields and `*`. `*` follows a reference or enters a box. An index ends a path: `values[0]` captures `values`.
3. A path inside another captured path is left out, and the outer path gets the stronger mode. `[^name]` still moves the whole name in.
4. The closure resolves each path once, when it is created. A closure over `counter.*` points at the old target of `counter`, also after `counter` gets a new value.

### Rules

- **R53. Closures capture places.** This replaces the name rule of R31. The rest of R31 stays.
  - A closure captures each path that `findCapturedPlaces` returns.
  - Creating the closure borrows each path like `*path` or `&path`. So R2 applies: `&counter.*` is allowed when `counter` is a write reference, even a `val`.
  - The closure holds those loans until its last use, as before. Like a call result (R52), it holds only `keep` loans on the holders it was reached through.
  - In the closure body, each captured path stands for an unknown outer place, as a parameter does. R33 still applies: the body cannot move a captured value out, and cannot store a new reference into a captured place.
  - A call through a closure reads everything its captured places reach (R34).
  - Two closures with disjoint paths, such as `stats.hits` and `stats.misses`, do not conflict. Two closures that write the same path conflict (R9).
  - Example. After `var bump = () => { counter.* = counter.* + 1; };`, the code may give `counter` a new target and still call `bump`. A write to the old target is rejected while `bump` is still called (R9). So is a new value for `stats` while a closure over `stats.hits` is still called.

### Decisions

1. The checker stores the loans of a captured path at `closure.<path>`, with `/` for `.`, such as `bump.counter/*`. The key must not contain a `*` segment, or the loans would not count as part of the closure's value.
2. In the closure body, the root of each captured path is a parameter of its declared type, as in slice 7. The body reaches a captured place through that parameter, for example `counter.*` through the unknown holder `counter`. The body reaches nothing else of the root, because `findCapturedPlaces` lists every place that the body uses.
3. The result of a closure may point into its captured places only. `*` on a box is the cell `box` there, as everywhere in the checker.
4. The type pass uses the same captured paths for the `writes` flag of a closure type. So a closure that writes only through `counter.*` writes, and a call needs a `var` or a write reference (R32).
5. In the checker and in the type pass, a call of a name that holds a write reference to a writing closure counts as a write to that name. Before this slice, the type pass counted it as a read. The interpreter still counts it as a read, so the checker is stricter there, but not unsound.

### Why R53 is sound

1. At run time, a closure holds one reference for each captured path, resolved when it is created. That is the same as a structure value built from the borrows `*path` and `&path`. The checker builds the same loans, and holds them for the closure's lifetime (R7), as for any value with references inside.
2. The holders on a path need no lock, for the reason of R52: the closure points past them and never follows them again. A holder matters only through its own loans, and the `keep` loan keeps those in use. So the holder can get a new target while the closure is used.
3. Two captured paths of one closure are borrowed while the closure is under construction (R19). If they overlap and one writes, the second borrow conflicts with the first.
4. The body cannot reach the root by another way. Every place it uses lies inside a captured path. So the body sees each captured place as one unknown place, and the two sides of the closure agree on what it touches.

### Left out

- A direct borrow such as `&counter.*` still locks `counter` with its own access kind, as noted for R52. A closure over `counter.*` does not. Slice 18 changes this (R57).
- A closure cannot capture a place behind an index. `values[0]` captures all of `values`, because the checker cannot tell indexes apart.

## Slice 16: recursive structures

### The language of slice 16

No new syntax. A structure or union may refer to itself through a reference, a `Box` or a `List`. A union ends the recursion.

```
item Node = structure { value: int; next: Link; };
item Link = union { End: int, Next: *Node };
item Tree = moving union { Leaf: int, Branch: Box<Fork> };
item Fork = moving structure { left: Tree; right: Tree; };
```

A type still cannot contain itself inline (type rule). A type that holds itself through a box holds a box, so it is a moving type (R18, R49).

### Rules

- **R54. Recursive types.** Every function of the checker and the type pass that walks a type stays finite.
  - A path names a place, as before. `normalizeSegments` in `src/types.ts` gives each path one finite name. A step that leaves a value's memory or enters memory it owns can close a cycle: `*` through a reference or a slice, `box` into a box, `_` into the elements of a list.
  - A `*` step that enters a type that already occurs earlier on the path becomes the summary `**`. Example: `node.*.next.Next.**` stands for the second node behind the parameter `node` and every node behind it. The first node `node.*` stays precise.
  - A `box` or `_` step that enters an inline-recursive type becomes the summary `box**` or `_**` at once. A type is inline-recursive if a value of it can hold another value of it through boxes and lists. Example: every fork of a tree in `tree` is `tree.Branch.box**`.
  - A step that enters the type of a summary earlier on the path ends in that summary. A `**` summary takes any such step. An inline summary takes only a step of its own kind, without a `*` or `**` step in between, so it never stands for memory outside the value that holds it.
  - A summary is like `l._` (R28). It stands for many values, so a store into it, or into a place inside it, is a weak update.
  - A summary overlaps what it summarizes. A place inside an inline summary, such as `tree.Branch.box**.left`, holds the summary again: a value read from it holds the references of the whole summary, at the route back to it (`Branch.box**`), and an access to it overlaps every place inside the summary (R12).
  - `**` follows references, so a place inside it is not inside the value of the place before it. `box**` and `_**` stay inside the value, like `box` and `_`.
- **R55. `.*` at the end of an arrow is transitive.**
  - On a structure, `-> node.*.*` means every place that the references inside `node.*` point at, and every place that those reach, transitively. The callee checks with that set, and the caller resolves the arrow to the same set.
  - Example. `last(node: *Node): *Node -> node.*, node.*.*` returns the first node or any node it leads to.
  - On a declared type parameter, `.*` keeps the meaning of R36. A generic body cannot follow references inside a `T`.

### Decisions

1. **A plain arrow does not cross references.** An arrow allows the places inside the place it names (R24), but only through fields, boxes and list elements. So `-> pair.*` does not allow `pair.*.start.*`, and the body needs `-> pair.*.*` or `-> pair.*.start.*`. Until this slice, the callee compared paths as strings and allowed `pair.*.start.*` under `-> pair.*`. The caller then narrowed the result to places inside the pair and found none. No program broke, because the result still kept the pair and its references in use (R7). But the caller rejected for the wrong reason, such as R10 when the pair ended. The same applies to R22: a reference behind a write reference parameter points within its old target, or within a place an arrow names, without following references there.
2. A closure result may still point anywhere its captured places reach. A call through a closure resolves its result to all of that (R34).
3. In a callee, `node.*` and the summary `node.*.next.Next.**` are disjoint places, as two parameters are. That assumes a chain without a cycle of write references. A cycle of read references can exist in an arena, but read references do not conflict with each other. The prototype does not test cycles.

### Why R54 is sound

1. Every path the checker builds goes through the normalizer: `stepCell`, the targets of the parameter state, the keys of a store, `items`, `append`, `drain`, `narrowToType` and the arrows. So one place has one name.
2. A summary only joins places. Each holder in a summary has the targets of all of them, and each loan on it overlaps all of them. Stores into it are weak, so no target is lost.
3. An inline summary never joins memory behind a reference. So a strong store into a precise place, such as `tree = Tree.Leaf(0)`, can drop the holders of the summaries inside it: the whole value is gone.
4. A value can move from inside a summary into a precise place, for example with `replace(&fork.*.*.left, ...)`. The value then takes the references of every value in the summary, at the route back to it. A test checks that a reference to a leaf two levels deep stays in use.
5. Inline summaries start at the first step, so the name of a part of a value does not depend on how deep the value sits. A value read from `tree.Branch.box**.left` and stored in `other` has the same shape as a tree built in `other`.

### Left out

- The forks of a tree are one place from the first fork on. So `&fork.*.*.left` and `*fork.*.*.right` conflict when both forks come from boxes. A fork in a local or behind a parameter is precise: its subtrees are disjoint.
- A cursor that walks a tree with `cursor = *fork.*.*.left` is rejected: the borrow locks `fork`, which was reached through `cursor` (the "Left out" of R52). A recursive function walks a tree instead.
- The generator does not make recursive types yet, so the fuzzer does not cover this slice.

## Corrections from the review of `reference-rules.md` (2026-12-21)

An independent review found three holes. Each one is a program that the checker accepted and the interpreter broke. `tests/review-holes.test.ts` has a regression test for each case. `FINDINGS.md` describes them.

- **R24, corrected: "into" includes list elements.** An arrow allows every place inside the place it names, through fields, cases, boxes and list elements. The callee already checked R21 and R22 this way (`isWithinInline`). The caller now narrows a target the same way: `narrowToType` also steps into `l._` (R28). Example: the result of `firstOf(l: *List<*int>): **int -> l.*` points at `refs._` in the caller, not at nothing. Before, a read through it lost its references, and a store through it was dropped.
- **R22, corrected: every reference the body can reach outside its frame.** The memory outside the frame is every place behind a reference that a parameter's value holds. That includes places behind a write reference inside a `^` parameter or a closure parameter, such as `lever.handle.*`, and places behind a second reference, such as `writers.*._.*`. At every exit, each reference in that memory points within its old target. A reference inside the place behind the parameter's own write reference, such as `selection.*.target`, may also point where an arrow of that parameter allows. That is the only place where the caller adds an arrow's targets. A reference in a cell of an arena outside the frame may also point into that arena, as before.
- **R32 and R35, corrected (type rules): a generic call checks its arguments like a plain call.** With the types that the call gives the type parameters, each argument must fit its parameter: a closure type must allow what the closure owns and writes, a `*` parameter of a function type cannot take a closure that writes (R32), and `^` needs a place. In addition, a write reference parameter whose target contains a type parameter, such as `slot: &T` or `list: &List<T>`, needs an argument whose target can take every value that the call may store there.

### Why the corrections are sound

1. R24: the caller's result now has a target for every place that the callee may return under the arrow. Narrowing only adds the places inside a list where it found none before, so no loan is lost.
2. R22: after a call, the caller keeps every holder in its memory as it was, except where it adds an arrow's targets. The callee now proves that assumption for every holder it can change. It can change a holder only through write references (R2), and every such holder lies behind a reference that a parameter's value holds.
3. R32 and R35: a generic body uses a value of `T` only as a value of `T`. The checks at the call make sure that the values the body receives, and the values it stores into the caller's places, have types that those places allow.

### Left out

- A closure that a call gave back, or stored through an arrow, lost the loans of its captures. A function type had no reference paths, so no arrow covered it, and the caller dropped what the closure points at. This hole was found while fixing the third one. Slice 17 closes it (R56).

## Slice 17: closures that leave a call

### The language of slice 17

No new syntax. An arrow can end with `.*` on a parameter of a function type: `item pass(^value: (int) => int): (int) => int -> value.* = { return value; };`.

### Rules

- **R56. A closure holds references.** A value of a function type counts as holding references, like a value of a type parameter (R35, R36).
  - A result of a function type, or of a type with a function type inside, needs an arrow (R21). A closure that the body stores behind a write reference parameter needs a parameter arrow (R22).
  - In an arrow, `.*` at the end on a value of a function type means: wherever its captures point, transitively, as R55 says for structures.
  - Inside a body, a parameter of a function type points at the unknown place `value.*`, as a parameter of type `T` does. A call of the closure gives a result that may point into `value.*`, or into the closure itself (R34).
  - At the call, the result gets the loans of the captures of the argument closure, with their kinds: shared for a capture that the closure reads, unique for one that it writes. A place that the captures reach beyond that gets a shared loan, or a unique one if the closure type writes.
  - A type parameter `T` that a call binds to a closure type needs no extra rule: R36 resolves `.*` on `T` to the captures of the closure.
  - Example. After `var g = pass(^reader);`, where `reader` reads `sum`, `sum = 5;` is rejected while `g` is still called (R8).

### Decisions

1. In the caller, a closure that a call gives back holds its loans at the name itself, such as `g`, not at `g.<path>`. A closure literal still holds them at `g.<path>` (R53). A call of `g` reads both, like every holder inside a value.
2. The captures of a closure point at exact places, so the caller does not narrow them to a type (R24).
3. Following a reference narrows its targets to the referenced type. A closure, and a place inside one such as `value.*`, has no known type inside, so the narrowing keeps it. Without that, `val r = f(); slot.* = r.*;` with `f: () => **int` stored a reference without targets, and R22 did not see it.
4. A function that returns a closure needs a parameter for the arrow. So `item make(): (int) => int` cannot return a closure, even one that captures nothing. This is the same as for a result of type `*int`.

### Why R56 is sound

1. At run time, a closure holds one reference for each captured path (R53). So a closure is a value with references inside, like a structure. R56 gives it the checks that R21, R22 and R55 give a structure.
2. In the callee, the captures of a closure parameter are one unknown place, `value.*`. The body can reach them only by passing the closure on or by calling it. A call gives references into `value.*` or into the closure (R34). R21 and R22 check every reference that leaves the body against the arrows. No arrow names the closure itself, because it ends with the call or moves into the result.
3. The caller resolves `value.*` to every place that the captures of the argument reach, transitively. That contains every place the body can reach through the closure. The loans on the captures keep their kinds, so a writing closure that comes back still holds a unique loan on what it writes.
4. A generic body cannot call or follow a value of `T` (R35). So a closure bound to `T` leaves the body only as a whole value, and its references are exactly the captures of the argument.
5. The narrowing of decision 3 only keeps targets that it dropped before. No loan is lost.

### Left out

- A function type still has no arrows of its own (slice 7). So the result of a call of a closure may point anywhere the closure reaches.
- The random signatures of the generator have no closure results and no closure parameters by value. Closures leave a call only through the templates `c3` and `c4`.

## Slice 18: direct borrows keep their path

### The language of slice 18

No new syntax. Only the checker changes.

### The problem

A direct borrow was stricter than the same borrow through a helper function. Pulling code into a function must never make it more permissive.

```
item Stock = structure { count: int; total: int; };
item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };
var depot = Stock { count = 1, total = 2 };
val keeper = &depot;
val held = &keeper.*.count;
keeper.*.total = 5;
held.* = 3;
```

The checker rejected `keeper.*.total = 5;`, because the borrow took a unique loan on `keeper`. With `val held = countOf(&keeper.*);` it accepted the program, because R52 gives a call result only `keep` loans on the holders it was reached through. Rust accepts the direct version and rejects the helper version.

### Rules

- **R57. A direct borrow works like a call result.**
  - `&place` and `*place` take a loan of their own kind on the target places: unique for `&`, shared for `*`.
  - On each holder on the path, they take only a `keep` loan (R52 decision 1). So the holder stays in use, and its own loans stay in use (R7). But the borrow does not lock the holder.
  - The same applies to `items` and `mutableItems`, to `match` bindings (R50) and to `for` bindings (R29). Closures already work this way (R53).
  - A value that leaves its place as a whole takes the loans of the holders inside it to a new owner. That is a copy, a move, a borrow of the place itself, a captured place, or the old value of `replace`. Each of those loans is checked again, like an access with the loan's kind (R8, R9). A borrow with `*` checks them as reads. The check follows chains of references: `&keeper` also gives access to everything behind `keeper`. Read access to a whole arena reaches only its allocation state `#alloc` (R43).
  - (Replaced by R58.) An access through a holder is exempt from the loans of the holders it was reached through (R9). It is not exempt from a holder that may have been reached through the accessing holder, on any path. Example: after `held = &keeper.*` and `keeper = &held.*`, a write through `held` conflicts with `keeper`.
  - Example. In the program above, `keeper.*.total = 5;` is allowed. `keeper.*.count = 5;` is rejected while `held` is in use (R9). So is `depot.total = 5;`, because `held` keeps `keeper` in use. `poke(keeper);` is rejected too: the call could write `depot.count` without a path through `keeper`.

### Decisions

1. `buildGraph` turns `match` and `for` bindings into borrows, so the `borrow` case covers them. The hidden holder of a `for` loop now has only a `keep` loan from the binding. So a binding kept in a name stays valid after the loop, while its own loan still locks the list.
2. R52 decision 4 said that a holder can be moved while a call result reached through it is in use. That was a hole: `poke(keeper)` gave the callee a write reference to all of `depot`. Now the move is rejected when the holder's loans conflict with the result's loans. A new value and the end of the holder's block are still allowed.
3. `create` still takes shared loans on the holders on its way to the arena. This slice does not change it.
4. A function body sees the target of a parameter `keeper` as the place `keeper.*`. That path is inside `keeper` (R12), so a write through `keeper.*` (R13) overlaps every loan behind it. So R57 and R52 do not help for a parameter inside a function body: `keeper.*.total = 5` is still rejected there while `&keeper.*.count` is in use. The overlap also rejects a move of the parameter while a borrow through it is in use, which the new check of leaving values does in the caller.

### Why R57 is sound

The argument of R52 carries over. The new part is the holders on the path: before this slice, a borrow locked them, and now it keeps them in use only.

1. A borrow keeps a real loan on its target places. Every access to an overlapping place conflicts with it (R8, R9, R12), unless it goes through the borrow itself or through a reference derived from it. An access through the holder `keeper` is not exempt from the loans of `held`, because `held` was reached through `keeper`, not the other way round. So `keeper.*.count = 5` and `val copy = keeper.*` are rejected while `held` is in use, and `keeper.*.total = 5` touches only a disjoint place.
2. The holder keeps its own loans in use through the `keep` loan (R7). So an access to `depot` through another name still conflicts with the loan of `keeper` on all of `depot`.
3. A new value for the holder, or the end of its block, ends only the holder. The borrow points at `depot.count`, not at `keeper`, so nothing breaks. Freeing the target itself conflicts with the borrow's own loan (R10).
4. The holder's whole capability can leave in one way only: its value leaves as a whole. That is a move or a copy, a borrow of the holder itself (`&keeper`), a capture of it, or the old value of `replace`. The new owner can be a callee, whose body the caller does not see. So the checker checks each loan that leaves again, as an access. The borrow is not a parent of the holder, so it is not exempt, and a conflicting loan rejects the program. Before this slice, the lock on the holder rejected these programs. With R52 alone, four of them were holes (see `FINDINGS.md`).
5. A borrow of a part of the holder's target, such as `&keeper.*`, accesses that part (R13), so it conflicts with the loans of `held` where they overlap. The same holds for `items`, `match` and closures over places behind `keeper`.
6. (This argument was wrong. See R58.) The exemption of R9 is right only if the accessing holder was really reached through the exempt holder, on every path. A holder can get a new value while a borrow reached through it is in use. If that new value comes from the borrow, as in `keeper = &held.*`, the parent link of `held` points at a holder that is now derived from `held`. A merge of paths can create the same link. In both cases `keeper` may be reached through `held`, so a write through `held` is not exempt from `keeper`. Any other new value for `keeper` that overlaps the target of `held` needs an access that conflicts with `held`, because `held` is not exempt there.
7. A write slice and a `for` binding work the same way. The binding of each iteration has a unique loan on the elements. A binding kept after the loop holds that loan, so the next iteration, an `append` or a free of the list conflicts with it.

### Left out

- `create` still locks the holders on its way to the arena with shared loans.
- A function body still treats a write through a parameter as a write to every place behind it (decision 4). A fix would make `keeper` and `keeper.*` disjoint places, and would then need the check of leaving values for parameters too.

## After slice 18: permissions that hold on every path (2026-12-22)

A review of `core-model.md` named the exemption of R57 as a risk: it used parent links that hold on some path only. The risk was real (see `FINDINGS.md`).

### Rules

- **R58. An exemption needs a guarantee on every path.**
  - A reference has a set of permits: the holders whose loans an access through it never breaks.
  - A new reference through `via` permits `via` and every holder that `via` permits. If the checker does not know which of several holders the code follows, the rule for a merge applies.
  - At a merge, a permit for `h` stays only if both sides allow it. A side allows it if the reference permits `h` there, or if the reference and `h` share no place there.
  - A new value for `h` ends the permits for `h`, unless the new value shares no place with the reference that has the permit.
  - An access through `via` is exempt from `via` and from what `via` permits. The exemption no longer follows parent links.
- **R59. A place that stands for many values cannot hold two related write references.**
  - The parents of a reference are now all holders it may have been reached through, directly or not, on some path. For a call result, they include every holder that the arguments reach.
  - A store into an element of a list, a recursive summary or a place in an arena is rejected with R9 if the holder there is a parent of the new reference, both share a place, and one of them has a unique loan on it.

### Decisions

1. Targets, loans and parents are possible facts, so a merge unites them. Permits are guarantees, so a merge keeps what holds on both sides.
2. "Shares no place" is part of the merge rule. Without it, `if ? { m = &r.*; } else { m = &w.*; }` would lose both permits, and later uses of `r` and `w` would reject safe programs.
3. R59 rejects the store, not the later access. After the store, one holder stands for both references, and no later check can tell them apart.

### Why R58 and R59 are sound

This is an argument, not a proof.

1. When a reference is made through `via`, the checker tests that access against every holder in use (R8, R9). So each holder in use is permitted by `via`, or shares no place with the target. The new reference has the same target, so it inherits exactly this result.
2. The result stays true while neither the reference nor the holder gets a new value. A new value for the reference brings its own permits. A new value for the holder ends the permit if they share a place.
3. At a merge, the run took one of the two sides. The permit is right on both, so it is right for the run.
4. For a holder that stands for many values, points 1 to 3 need one more fact: an access through one value does not break the loans of another value in the same holder. Two values can only share a place with a write reference if one was reached through the other. R59 rejects that store. A move of the older one into the same holder is an access through it, so it conflicts with the newer one (R57).
5. The analysis still terminates. The loans of a holder only grow at a merge, so a pair of references can lose "shares no place" once. After that, a lost permit cannot come back.
