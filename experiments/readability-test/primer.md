# Matcha primer

Matcha is a new language. This primer teaches a small model of it: the language of the reference checker. The checker decides whether a program is accepted. Values never matter to it, so the language has only integers, `+`, and `?`, a condition with an unknown value. The checker treats both outcomes of every `?` as possible.

## Program shape

A program is an optional first line `explicit frees;`, then structures, functions and statements in any order. `//` starts a comment. Every name in the whole program must be unique: locals, parameters, loop and `match` bindings, also in different functions. Type names start with a capital letter.

```matcha
var count = 1;          // a place that can change
val step = 2;           // a value that never changes
count = count + step;
if ? { count = 0; } else { count = 1; }
while ? { count = count + 1; }
{ val inner = 3; }      // a block; `inner` ends at its `}`
```

## References

`*place` makes a read reference (type `*T`), and `&place` makes a write reference (type `&T`). `r.*` is the place a reference points at. Copying a `*` reference is free. A `&` reference moves: after `val b = a;` the name `a` is used up. To lend a write reference and keep it, pass a new borrow: `&writer.*`.

**Rule: many readers or one writer, per path.** While a `*` reference into a place is in use, nobody writes, moves or frees the place. While a `&` reference into a place is in use, the place is used only through that reference. A path is a name with fields, such as `line.from.x`. `line.from` and `line.to` are separate paths, but `line` covers both.

**Rule: a reference is in use until its last use.** Not until the end of its block.

```matcha
var total = 1;
val reader = *total;
val copy = reader.* + 1;   // last use of `reader`
total = 5;                 // fine: `reader` is no longer in use
val writer = &total;
writer.* = writer.* + 1;
val seen = total;          // fine: last use of `writer` was the line above
```

```matcha
var total = 1;
val reader = *total;
total = 5;                 // error: `reader` is still in use on the next line
val copy = reader.*;
```

## Structures

```matcha
item Point = structure { x: int; y: int; };
item Lever = moving structure { handle: &int; spare: int; };
var point = Point { x = 1, y = 2 };   // a literal names every field
val left = *point.x;
point.y = 3;                          // fine: `point.y` and `point.x` are separate paths
val sum = left.* + point.y;
var target = 0;
val lever = Lever { handle = &target, spare = 1 };
val other = lever;                    // a moving structure moves, so `lever` is used up
```

A structure that holds a `&` reference, a `Box`, a `List` or another moving value must be a `moving structure`. A field of a `val` cannot be written. A structure cannot contain itself, also not through a reference or through another structure.

## Functions and arrows

`item name(parameters): ResultType -> arrows = { ... return value; };` declares a function. A function without a result returns `unit`. The final `return` stands right before the closing `}`, and an earlier `return` can stand anywhere, also in a loop. A call is an expression. Any call can also stand alone as a statement, as in `getX(*cursor);`, and then its result is dropped. In explicit mode, dropping a result that owns memory is an error.

**Rule: arrows say where a result or a stored reference may point.** Every reference in a result needs an arrow. `-> a.*` means "into the place behind parameter `a`". `-> items[_]` means "into an element of slice `items`". `{ field -> path }` gives one arrow per field of a structure result. A function cannot return a reference to its own local. A write reference parameter needs an arrow too if the function stores a reference behind it: `slot: &Holder -> value.*`, or per field `slot: &Pair { end -> value.* }`. At the call, the stored reference may point at its old target or at the new one.

**Rule: calls read what their arguments reach.** A call counts as a use of every reference that its arguments reach.

```matcha
item Point = structure { x: int; y: int; };
item Pair = structure { start: *Point; end: *Point; };
item getX(point: *Point): *int -> point.*.x = { return *point.*.x; };
item pick(first: *Point, second: *Point): *Point -> first.*, second.* = {
    if ? { return first; }
    return second;
};
item order(from: *Point, to: *Point): Pair { start -> from.*, end -> to.* } = { return Pair { start = from, end = to }; };
item retarget(slot: &Pair { end -> value.* }, value: *Point): unit = { slot.*.end = value; };
var cursor = Point { x = 1, y = 2 };
var other = Point { x = 3, y = 4 };
val reader = getX(*cursor);
cursor.y = 5;                    // fine: the arrow says `reader` points into `cursor.x` only
val chosen = pick(*cursor, *other);
var both = order(*cursor, *cursor);
retarget(&both, *other);         // `both.end` may now point at `cursor` or `other`
val sum = reader.* + chosen.*.x + both.end.*.y;
```

```matcha
item Point = structure { x: int; y: int; };
item pick(first: *Point, second: *Point): *Point -> first.*, second.* = { return first; };
var cursor = Point { x = 1, y = 2 };
var other = Point { x = 3, y = 4 };
val chosen = pick(*cursor, *other);
other.x = 0;                     // error: the arrows say `chosen` may point into `other`
val x = chosen.*.x;
```

`^name: T` takes ownership of a moving value, and the caller passes it with `^`: `consume(^box)`.

## Boxes, lists and loops

`Box(value)` puts a value on the heap, with type `Box<T>`. `b.*` is that value, and it belongs to the box: freeing, moving or replacing the box ends it. `List(a, b)` builds a list of type `List<T>`. A list has no index of its own: `items(list)` borrows its elements as a read slice `[]T`, and `mutableItems(list)` as a write slice `[&]T`. For a slice `view`, `view[1]` is the element itself, and the index can be any integer expression. `val copy = view[1];` copies the element, so `copy` does not depend on the list, but a moving element cannot be taken out this way. `*view[1]` is a read reference to the element, and `&view[1]` a write reference through a write slice. Such a reference goes through `view`, so it keeps `view` and the list in use. `items(list)[0]` does not parse, so bind the slice first. `append(list, value);` grows a list, which is a write to the whole list. `for x in slice { }` binds a reference to each element, and the list stays locked for the whole loop. All elements of a list count as one place.

```matcha
item firstOf(values: []int): *int -> values[_] = { return *values[0]; };
var numbers = List(1, 2);
val first = firstOf(items(numbers));
val seen = first.*;
append(numbers, 3);             // fine: `first` is no longer in use
for number in mutableItems(numbers) { number.* = number.* + 1; }
item unbox(^taken: Box<int>): int = { return taken.*; };
var boxed = Box(4);
boxed.* = boxed.* + 1;
val value = unbox(^boxed);      // `boxed` is used up
```

```matcha
var numbers = List(1, 2);
val view = items(numbers);
val copy = view[1];             // an `int`: a copy of the element
val element = *view[1];         // a `*int` into the list, through `view`
append(numbers, 3);             // error: the list may move, but `element` keeps `view` in use
val seen = copy + element.*;
```

## Closures and generics

`(n: int) => expression` or `(n: int) => { statements return value; }` makes a closure. It borrows the outer names it uses: with `&` if it writes them, with `*` otherwise, until its last call. `[^name] () => ...` moves a value in. A closure that writes must be a `var` to be called. Function types look like `(int) => int`. A parameter `action: *(int) => int` takes a closure that only reads, and `action: &(int) => unit` also one that writes. Pass a closure as `*name` or `&name`. A closure's result may point into the closure and into everything its captures reach. In an arrow, `action.*` names all of that for a closure parameter `action`. A closure captures whole names, not fields or paths. So writing through a captured write reference, as in `counter.* = 1` with a parameter `counter: &int`, counts as writing the name `counter`. That needs a `var`, or a move into the closure: `[^counter] (n: int) => { counter.* = counter.* + n; }`.

`item first<T: Copyable>(values: []T): T -> values[_].* = { ... };` is a generic function. `T: Copyable` allows copies. `.*` on a value of type `T` means "wherever its references point".

```matcha
item applyToThree(action: *(int) => int): int = { return action(3); };
item first<T: Copyable>(values: []T): T -> values[_].* = { return values[0]; };
var total = 0;
val step = 2;
var addToTotal = (amount: int) => { total = total + amount; };
addToTotal(5);                  // the last call: the loan on `total` ends here
val addStep = (n: int) => n + step;
val five = applyToThree(*addStep);
total = 0;                      // fine: no closure that captures `total` is still in use
val targets = List(*total);
val got = first(items(targets)); // `got` points where the list's references point: at `total`
val seen = got.*;
```

## Explicit frees

With `explicit frees;` as the first line, memory is freed by hand. Without it, it is freed at the end of the owner's block.

**Rule: owners must be consumed in explicit mode.** A `Box`, `List`, `Arena`, a structure or union that holds one, and every `File` (in both modes) must be moved, freed, closed or drained on every path before its name ends. An assignment cannot overwrite an owner. A statement such as `makeBox();` drops its result, so it is an error when the result is an owner.

- `free(x);` frees everything `x` owns. `open()` gives a `File`, `size(f)` reads it, and `close(f);` closes it.
- `defer free(x);` runs at the end of the enclosing block or function, on every exit. `errdefer free(x);` runs only when the function is left through an error.
- `for x in drain(list) { }` moves each element out. Each `x` must be consumed in its iteration.
- `replace(&place, value)` writes a new value and gives back the old one, which the receiver must consume.

```matcha
explicit frees;
val boxes = List(Box(1), Box(2));
for b in drain(boxes) { free(b); }
var current = Box(3);
val old = replace(&current, Box(4));
free(old);
defer free(current);
val file = open();
val bytes = size(file);
close(file);
```

```matcha
explicit frees;
val b = Box(1);
if ? {
    free(b);
}                               // error: on the other path, `b` still owns its box
```

## Arenas

`Arena()` makes an arena. `create(a, v)` moves `v` into a new cell and gives a `*T` to it, and `createMutable(a, v)` gives a `&T`. `a` is the arena, or `r.*` for a reference `r` to it. `v` must own nothing. The cells live until the arena is freed. Borrowing, moving or freeing the whole arena overlaps every cell in it. So while a borrow such as `val handle = *pool;` is in use, no cell can be written. Making a cell with `create` or `createMutable` is no conflict with such a borrow. A cell made through the borrow, as in `create(handle.*, 3)`, keeps `handle` in use as long as the cell's reference is in use.

A result arrow `-> new a.*` says "a new cell of arena `a`", where `a` is a `*Arena` or `&Arena` parameter. Two results of such calls never overlap, and they do not keep the borrow of the arena in use. A plain arrow `-> a.*` means "somewhere in the arena", so such a result overlaps every cell.

```matcha
explicit frees;
item cellOf(arena: *Arena, start: int): &int -> new arena.* = { return createMutable(arena.*, start); };
val pool = Arena();
val handle = *pool;
val first = cellOf(handle, 1);
val second = cellOf(handle, 2);    // last use of `handle`
first.* = 10;                      // fine: `handle` is no longer in use, and `second` is another cell
val third = createMutable(pool, 3);
second.* = first.* + third.*;
free(pool);
```

```matcha
explicit frees;
val pool = Arena();
val handle = *pool;
val cell = createMutable(pool, 1); // fine: making a cell is no conflict
cell.* = 2;                        // error: `handle` covers every cell, and it is used on the next line
val other = create(handle.*, 3);
free(pool);
```

## Errors

A function that can fail has `!` after its result and arrows. `fail;` leaves it with an error. `try call(...)` calls such a function: if the call fails, the caller fails at this point too. Every call of a failing function needs `try`. At the top level, a failure ends the program.

```matcha
explicit frees;
item check(): unit ! = { if ? { fail; } };
item makeBox(): Box<int> ! = {
    val b = Box(1);
    errdefer free(b);           // runs only if `check` fails
    try check();
    return b;
};
val made = try makeBox();
free(made);
```

## Unions and `match`

`item Shape = union { Circle: int, Spot: *Point };` declares a union. `Shape.Circle(5)` builds a value of the case `Circle`. A union with a moving case must be a `moving union`. `match place { ... }` runs the arm of the active case and binds a `*` reference to its payload. `match &place` binds a `&` reference. Every case needs exactly one arm. While a binding is in use, the union cannot be assigned, moved or freed.

An arrow can name a case. `-> s.*.Circle` points into the payload inside the union, so a result keeps the union locked. `-> s.*.Spot.*` follows the payload reference to its target, so it covers only that target, not the union.

```matcha
item Point = structure { x: int; y: int; };
item Shape = union { Circle: int, Spot: *Point };
item spotOf(figure: *Shape, fallback: *Point): *Point -> figure.*.Spot.*, fallback.* = {
    match figure.* {
        Circle(ignored) => { return fallback; }
        Spot(target) => { return target.*; }
    }
    return fallback;
};
var center = Point { x = 1, y = 2 };
var shape = Shape.Spot(*center);
val found = spotOf(*shape, *center);
shape = Shape.Circle(1);        // fine: `found` points at `center`, not into `shape`
match &shape {
    Circle(radius) => { radius.* = radius.* + found.*.x; }
    Spot(spot) => { val x = spot.*.*.x; }
}
```

## Checking a program

`check-matcha.sh program.mt` prints the checker's verdict: `accepted`, or the first error with a rule number and a line. Then it runs the program in an interpreter on every combination of `?` outcomes and reports any real memory error. Last, it prints the final values of top-level integer names when every `?` is false.
