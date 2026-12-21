// Stack and ownership
item Point = structure {
    x: int;
    y: int;
};

item Line = structure {
    from: Point;
    to: Point;
};

// The binding `line` represents the value on the stack that holds the two points.
// It is the owner of the line structure as well as the two points from its fields.
val line = Line {
    from = .{ x = 0, y = 0 },
    to = .{ x = 5, y = 5 },
};

// `var` creates a mutable place.
var origin = Point { x = 0, y = 0 };
// `origin` can be mutated.
origin.y = 4;

// A `structure` is plain: an assignment copies it, and both names stay usable.
var copied_origin = origin;
copied_origin.x = 9;               // `origin.x` is unchanged.

// References

// A reference points at memory that something else owns. Writing is a capability, marked with `&`.
// `*T`   reads one value.          `&T`   writes one value.
// `[]T`  reads a run of values.    `[&]T` writes a run of values.

// The sign that takes a reference matches the type. `.*` follows a reference to its value.
val origin_reader = *origin;   // *Point
val origin_writer = &origin;   // &Point, allowed because `origin` is a var
origin_writer.*.x = 7;         // Writes to `origin`.

// A reference blocks the place it points at, for as long as the reference is in use.
// - A live `*` reference: the place can be read, but not written. Many readers are fine.
// - A live `&` reference: the place cannot be read or written through any other name.
// Other places stay free: a reference to `line.from` does not block `line.to`.
// "In use" lasts until the last read of the reference's value: also later in the same statement,
// and also through other references, such as a reference to the reference.
var cursor = Point { x = 0, y = 0 };
val cursor_reader = *cursor;
// cursor.x = 1;                   // error: `cursor_reader` is still in use
val cursor_x = cursor_reader.*.x;  // The last use of `cursor_reader`.
cursor.x = 1;                      // OK: no reference to `cursor` is in use.

// The compiler tracks which place points into which other place: `reader -> cursor`.
// While an arrow is in use, its target cannot be freed.
var reader = *cursor;              // reader -> cursor
{
    val inner = Point { x = 1, y = 1 };
    reader = *inner;               // reader -> inner
}                                  // `inner` is freed here.
// val inner_x = reader.*.x;       // error: `reader` points into `inner`, and `inner` is gone

// Arrows form chains. A reference that is in use keeps each place in use that it can reach.
val direct_reader = *cursor;           // direct_reader -> cursor
val chained_reader = *direct_reader;   // **Point, chained_reader -> direct_reader -> cursor
// cursor.x = 1;                       // error: `chained_reader` reaches `cursor` through `direct_reader`
val reached_x = chained_reader.*.*.x;  // The last use. `direct_reader` and `cursor` are free again.

// The chain rule holds for places, not only for names. A field that holds a reference is a place with an arrow.
item PointPair = structure {
    start: *Point;
    end: *Point;
};
val corners = PointPair { start = *cursor, end = *origin }; // corners.start -> cursor, corners.end -> origin
val viewer = *corners;                 // viewer -> corners
// cursor.x = 1;                       // error: `viewer` reaches `cursor` through `corners.start`
val viewed_x = viewer.*.start.*.x;     // The last use. `corners`, `cursor`, and `origin` are free again.

// An assignment copies a `*` reference. The copy points at the same target, not at the first reference.
val copied_reader = direct_reader;     // copied_reader -> cursor
// An assignment moves a `&` reference, because two copies would be two writers.
val first_writer = &cursor;            // first_writer -> cursor
val second_writer = first_writer;      // second_writer -> cursor. `first_writer` is consumed.
second_writer.*.x = 8;                 // The last use. `cursor` is free again.

// Functions and references

// A function with no reference in its signature borrows nothing. Plain arguments are copied in.
item addPoints(first: Point, second: Point): Point = .{ x = first.x + second.x, y = first.y + second.y };
val sum = addPoints(cursor, origin);
cursor.x = 5; // OK: `sum` is its own value. Nothing is blocked after the call.

// A function that keeps no reference borrows only for the call. After the call, nothing is blocked.
item moveRight(point: &Point): unit = { point.*.x += 1; };
moveRight(&cursor);
cursor.x = 0; // OK: the borrow ended with the call.

// A function that returns a reference says which path it points into, with an arrow: `-> point.*.x`.
// An arrow path is written like code: `.*` follows a reference.
item getX(point: *Point): *int -> point.*.x = *point.*.x;
val cursor_x_reader = getX(*cursor);
// cursor.x = 2;                     // error: `cursor_x_reader` points into `cursor.x`
cursor.y = 2;                        // OK: only the path `cursor.x` is blocked.
val copied_x = cursor_x_reader.*;    // The last use. `cursor` is free again.

// The author chooses the precision. `-> point.*.x` leaves `cursor.y` free for the caller.
// `-> point.*` blocks all of `cursor`, and the function can later point at another field without breaking callers.

// With two reference parameters, the arrow names the one that the result points into.
item getXOfFirst(first: *Point, second: *Point): *int -> first.*.x = *first.*.x;
var left = Point { x = 1, y = 1 };
var right = Point { x = 2, y = 2 };
val left_x_reader = getXOfFirst(*left, *right);
right.x = 9;                       // OK: no arrow names `second`, so `right` is free after the call.
// left.x = 9;                     // error: `left_x_reader` points into `left.x`
val left_x = left_x_reader.*;      // The last use. `left` is free again.

// A result that can point into either argument lists both. Then both arguments are blocked.
item getRightmost(first: *Point, second: *Point): *Point -> first.*, second.* = if first.*.x > second.*.x { first } else { second };
val rightmost = getRightmost(*left, *right);
// left.x = 0;                     // error: `rightmost` can point into `left` or `right`
val rightmost_x = rightmost.*.x;   // The last use. `left` and `right` are free again.

// A returned structure with reference fields has one arrow for each field.
item makePair(first: *Point, second: *Point): PointPair { start -> first.*, end -> second.* } = .{ start = first, end = second };
val pair = makePair(*left, *right);
// left.x = 3;                     // error: `pair.start` points into `left`
// right.x = 3;                    // error: `pair.end` points into `right`
val pair_start_x = pair.start.*.x; // The last use of `pair`. `left` and `right` are free again.

// `.*` at the end of an arrow follows the reference field: the result points where the field points, not into the structure.
item getStart(pair: *PointPair): *Point -> pair.*.start.* = pair.*.start;
var other_pair = makePair(*left, *right);
val start_reader = getStart(*other_pair);  // start_reader -> left
other_pair = makePair(*right, *left);      // OK: `start_reader` does not point into `other_pair`.
// left.x = 3;                             // error: `start_reader` points into `left`
val start_x = start_reader.*.x;            // The last use. `left` is free again.

// A function can store a reference into a `&` parameter. The arrow then stands on that parameter.
item Selection = structure {
    target: *Point;
};
item select(selection: &Selection { target -> point.* }, point: *Point): unit = { selection.*.target = point; };
var selection = Selection { target = *left };
select(&selection, *right);
// right.x = 4;                    // error: `selection.target` may point into `right` now
// left.x = 4;                     // error: `selection.target` may still point into `left`
val selected_x = selection.target.*.x; // The last use of `selection`. `left` and `right` are free again.
// An arrow says where the field may point after the call. It adds a target and never replaces one,
// because the body may store on some paths only. (Changed on 2026-12-20, see the prototype's FINDINGS.md.)
// `append` on a `List` of references has the same form.

// The arguments of one call follow the same rule: a place passed with `&` cannot be passed a second time.
item copyX(target: &Point, source: *Point): unit = { target.*.x = source.*.x; };
copyX(&left, *right);              // OK: two different places.
// copyX(&left, *left);            // error: `left` is passed with `&` and with `*` in one call
getRightmost(*left, *left);        // OK: many readers are fine.
// The references inside a value that is still being built are in use until the statement ends,
// so `Lever { handle = &target, spare = target }` is an error too.
// A call may read everything its arguments reach, so a call counts as a use of all of it.

// Passing a `&` reference moves it. To keep it, pass a new reference to its target: `&writer.*`.
val left_writer = &left;
moveRight(&left_writer.*);         // A new `&Point` for this call. `left_writer` is locked during the call.
moveRight(left_writer);            // Moves `left_writer` into the call. It is consumed.
// left_writer.*.x = 0;            // error: `left_writer` was moved into `moveRight`

// A borrow passed to a call ends when the call returns. Afterwards, only what the result's arrows name stays locked.
item endOf(segment: &Line): &Point -> segment.*.to = &segment.*.to;
var path = Line { from = .{ x = 0, y = 0 }, to = .{ x = 1, y = 1 } };
val path_writer = &path;
val path_end = endOf(&path_writer.*);  // path_end -> path.to. The borrow `&path_writer.*` ends with the call.
path_writer.*.from.x = 5;          // OK: only `path.to` stays locked.
// path_writer.*.to.x = 5;         // error: `path_end` points into `path.to` and is used below
path_end.*.x = 2;                  // The last use of `path_end`.

// Slices

// A fixed array sits inline, like a structure. A range of it gives a slice: a reference to a run of elements.
var numbers: [4]int = [1, 2, 3, 4];
val first_two = numbers[0..2];     // []int
val first = first_two[0];          // Reads `numbers[0]`. The last use of `first_two`.
val last_two = &numbers[2..4];     // [&]int, allowed because `numbers` is a var
last_two[0] = 30;                  // Writes to `numbers[2]`.

// The compiler does not tell indexes apart. Each index and each range counts as the place `numbers[_]`.
val second = *numbers[1];          // second -> numbers[_]
// numbers[3] = 40;                // error: `second` points into `numbers[_]`
val second_value = second.*;       // The last use. All of `numbers` is free again.

// Unions

// A union holds one of several cases. `match` runs the arm of the active case. Each case needs one arm.
item Marker = union {
    Radius: int,
    Spot: *Point,
};
var marker = Marker.Spot(*cursor);
match marker {
    Radius(radius) => {
        val radius_value = radius.*;
    }
    Spot(spot) => {                // `spot` is a reference to the payload, a `**Point`.
        // marker = Marker.Radius(1); // error: `spot` points into `marker` and is used below
        val spot_x = spot.*.*.x;
    }
}
// `match &place` binds write references. A union with an owner in a case is a `moving union`.

// Heap values

item { heap } = import "standard";

// An allocator is a plain handle. It can be copied freely.
// The allocator it names lives until the program ends, so a stored handle never dangles.
val allocator = heap.page_allocator;

// A `Box<T>` owns exactly one value on the heap. It is the only pointer to that value.
// Creating it allocates, so it takes the allocator and needs `try`.
val boxed_point = try Box(Point { x = 1, y = 2 }, allocator);
// Nothing is freed on its own. An owner must be consumed on every path: moved, or freed with `free(^x)`.
// `free` takes no allocator, because the box remembers its own.

// An assignment moves the box: only the pointer is copied, and the old name is consumed.
val moved_point = boxed_point;
// boxed_point.get(); // error: `boxed_point` was moved to `moved_point`

// `get()` returns a reference to the value inside the box. The value is not copied.
val moved_x = moved_point.get().*.x;

// A place cannot be moved while an arrow into it is in use. A move counts as a write.
val point_reader = moved_point.get();  // point_reader -> moved_point
// val other_box = moved_point;        // error: `point_reader` points into `moved_point`
val reader_x = point_reader.*.x;       // The last use. `moved_point` can move again.

// A `^` parameter takes ownership. The call shows `^` too, and the argument is consumed.
item consumePoint(^point: Box<Point>): unit = {
    free(^point);                  // Without this line: error, `point` is still owned at the end of the function.
};
consumePoint(^moved_point);
// moved_point.get(); // error: `moved_point` was moved into `consumePoint`

// `defer free(^x);` right after the declaration frees `x` at the end of the block, on every way out.
// A free is a move, so it is an error while a reference into the value is in use.
// `free` takes apart everything that only owns memory: a list of boxes frees the boxes too.
// The rest of this file leaves out the frees at the end of the program.
var current = try Box(Point { x = 0, y = 0 }, allocator);
defer free(^current);

// An assignment cannot overwrite an owner, because the old value would be lost. `replace` gives it back.
// current = try Box(Point { x = 1, y = 1 }, allocator); // error: the old box in `current` is still owned
free(^replace(&current, try Box(Point { x = 1, y = 1 }, allocator)));

// A `List<T>` owns a growable buffer of values on the heap. It is the only pointer to that buffer.
// It gets its allocator once and stores it. An empty list allocates nothing, so it needs no `try`.
var points = List<Point>.empty(allocator);

// `append(self: &List<T>, ^element: T): unit ! OutOfMemory` can allocate, so it needs `try`.
// `^` works like an assignment: a plain value is copied, and an owner is moved.
try points.append(^cursor);        // `Point` is plain: `cursor` is copied and stays usable.
var boxes = List<Box<Point>>.empty(allocator);
val boxed_cursor = try Box(cursor, allocator);
try boxes.append(^boxed_cursor);   // `Box` is an owner: `boxed_cursor` is consumed.

// `items(self: *List<T>): []T -> self.*` returns a read slice of all elements.
val point_items = points.items();  // point_items -> points
// try points.append(^origin);     // error: `append` writes `points`, and `point_items` points into it
val first_point_x = point_items[0].x; // The last use. `points` is free again.
try points.append(^origin);        // OK. The buffer may move now, and no slice can see it.

// Writing needs a second method: `mutableItems(self: &List<T>): [&]T -> self.*` returns a write slice.
val writable_points = points.mutableItems(); // writable_points -> points
writable_points[0].x = 10;         // Writes to the first element. The last use. `points` is free again.

// `for` loops over a slice. The binding is a reference to each element: `*T` from `[]T`, `&T` from `[&]T`.
// The slice is in use until the loop ends, so the list is locked for the whole loop.
for point in points.mutableItems() {
    point.*.x += 1;                // `point` is a `&Point`. Writes to the element.
    // try points.append(^origin); // error: the loop's slice points into `points`
}

// A structure that must not be copied says so: `moving structure`. An assignment moves it, like a `Box`.
// That is a structure that holds an owner, or a write reference, because a copy would make two writers.
item Polygon = moving structure {
    corners: List<Point>;
};
// A `List` or `&` field in a plain `structure` is an error at the declaration.
// So a change from copy to move is always visible in the declaration. It cannot hide in a new field.

// A parameter of a moving type needs a sign: `*` reads, `&` writes, `^` takes ownership.
item countCorners(polygon: *Polygon): int = polygon.*.corners.items().length;
// item countCorners(polygon: Polygon): int = ...; // error: a moving value cannot be copied in silently
var shape = Polygon { corners = List<Point>.empty(allocator) };
val corner_count = countCorners(*shape); // The borrow is visible at the call.

// A function can create an owner and return it. The return moves it to the caller, and the caller owns it.
item createSquare(allocator: Allocator): Polygon ! OutOfMemory = {
    var corners = List<Point>.empty(allocator);
    try corners.append(^Point { x = 0, y = 0 });
    return Polygon { corners = corners }; // `corners` moves into the result. Nothing is freed here.
};
val square = try createSquare(allocator);

// Recursive structures

// A type can refer to itself through a reference or a box. A union ends the recursion.
item Node = structure {
    value: int;
    next: Link;
};
item Link = union {
    End: int,
    Next: *Node,
};
// `last` returns the first node or any node it leads to. `.*` at the end of an arrow follows every reference in turn.
item last(node: *Node): *Node -> node.*, node.*.* = ...;
// The compiler treats all deeper nodes as one place, like the elements of a list.

// Arenas

// An arena owns many values and frees them all at once. The arena itself is an owner, freed like a box.
var scratch = Arena.empty(allocator);
defer free(^scratch);              // Blocked while a value from `scratch` is in use.

// A value in an arena is not an owner. `create` moves it into a new place in the arena and gives a reference.
val near = try scratch.create(Point { x = 1, y = 2 });        // *Point, near -> scratch
val far = try scratch.createMutable(Point { x = 3, y = 4 });  // &Point, far -> scratch
far.*.x = near.*.x;                // Two values from one arena are two places, so both can be used at once.
// A value in an arena must own nothing, because the arena frees it without looking inside.

// A function that returns a new value in an arena says so with `new`. Each call gets its own place.
item makePoint(arena: *Arena, x: int): *Point -> new arena.* ! OutOfMemory = try arena.*.create(Point { x = x, y = 0 });
// A plain `-> arena.*` means "somewhere in the arena", so all its results count as one place.

// Errors

// A function that can fail says `!` after its result. `try` passes a failure on to the caller.
// Each way out of a block ends its names: its end, a `return`, and a failure. Each must account for each owner.
// `errdefer free(^x);` frees only when the block is left through a failure.
item collectBoxes(allocator: Allocator): List<Box<Point>> ! OutOfMemory = {
    var collected = List<Box<Point>>.empty(allocator);
    errdefer free(^collected);     // On success, `collected` is returned instead.
    val single = try Box(Point { x = 0, y = 0 }, allocator);
    try collected.append(^single);
    return collected;
};

// A value passed with `^` belongs to the call, also when the call fails. So an `errdefer` for it would free it twice:
//     errdefer free(^single);
//     try collected.append(^single); // error: if `append` fails, it has already consumed `single`
// An `errdefer` fits only values that stay in the function.

// Resources

// A resource such as a `File` has effects when it ends. It is consumed like any owner: `file.close()`.
// A destructor cannot fail. Work that can fail, such as `flush`, is a separate method that keeps the file open.
// A list of resources is consumed by a loop that moves each element out:
//     for ^file in drain(^files) {
//         file.close();
//     }

// Closures

// A closure is a small structure, and the places it captures are its fields. The compiler reads the body:
// a place that is only read is captured with `*`, and a place that is written is captured with `&`.
// A place is a path, such as `stats.hits` or `counter.*`. So two closures over different fields do not conflict,
// and a closure that writes through a captured write reference `counter.*` needs no `var` for `counter`.
// Not settled: inferring captures may change later to an explicit capture list, as in Mojo.
var total = 0;
var addToTotal = (amount: int) => { total += amount; }; // captures `&total`, so addToTotal -> total
addToTotal(5);
// total = 0;                      // error: `addToTotal` holds a write reference to `total` and is used below
addToTotal(1);                     // The last use. `total` is free again.

// A move into a closure is written in a list in front: `[^name]`. It happens when the closure is created.
val countSquareCorners = [^square] () => countCorners(*square); // The closure owns `square` now.
// countCorners(*square);          // error: `square` was moved into `countSquareCorners`
// A closure that owns something, or captures a `&`, is moving too: an assignment moves it.
// A closure body cannot move a captured value out. That would need closures that can be called only once.

// A function sees only the closure's type. The sign on the parameter says what it may do with the closure:
// `*` calls closures that only read, `&` also calls closures that write, `^` owns it and may call it once.
item runTwice(action: &(amount: int) => unit): unit = { action(1); action(2); };
runTwice(&addToTotal);             // `addToTotal` writes `total`, so it needs `&`, and it must be a var.
// A written function type, such as `(amount: int) => unit`, may stand for a closure that owns its captures.
// So a closure behind a reference can be called, but not copied out.
// A closure value goes only where its type allows at least what it does: writing, owning, or both.

// A function type that keeps a reference shows it with arrows, like a function signature. Preliminary.
// The closure stores `item` into `list`: `(list: &List<*Point> -> item.*, item: *Point) => unit`
// The closure stores `point` into its own captures: `(point: *Point) => unit { -> point.* }`
// No arrow means the closure keeps nothing. Parameter names are needed only where an arrow uses them.

// The result of a closure call always counts as pointing into the closure, if its type can hold a reference.
// It may point into the captures, and the caller cannot see them. So no arrow is written for it.
val owned_name = try String("Ada", allocator);
val getName = [^owned_name] () => owned_name.asText(); // `() => text`
val name_text = getName();         // name_text -> getName. `getName` is locked while `name_text` is in use.

// Text

// `text` is a read slice of bytes that are valid UTF-8. It is built in, like `[]T`, and it owns nothing.
// A literal is a `text` that points into the program itself. That memory is never freed,
// so a literal blocks nothing and can go anywhere.
val title = "Report";              // text

// Bytes become text only through an explicit check, which can fail. Nothing is copied.
// The check is not built in. A library function does it, for example:
// `validateText(bytes: []byte): text -> bytes[_] ! InvalidUtf8`
// A safe loop checks the bytes, then one unsafe cast makes the `text`.
var raw_bytes: [2]byte = [72, 105];
val greeting = try validateText(raw_bytes[0..2]); // greeting -> raw_bytes[_]
// raw_bytes[0] = 255;             // error: `greeting` points into `raw_bytes`. The write could break the UTF-8.

// A `String` owns growable text on the heap. It is library code: a `List<byte>` in a private field.
var report = String.empty(allocator);
try report.append("Total: ");      // `append(self: &String, addition: text)` copies the bytes in.
val report_text = report.asText(); // `asText(self: *String): text -> self.*`, so report_text -> report
// try report.append("42");        // error: `append` writes `report`, and `report_text` points into it
val report_length = report_text.length; // The last use. `report` is free again.

// The constructor makes a `String` from any `text`, such as a literal. It copies the bytes to the heap.
val owned_title = try String("Report", allocator);
val copied_title = try String(report.asText(), allocator); // Its own buffer. It keeps no reference to `report`.

// Generics

// A generic function is checked once, before a type is filled in, so its signature is the full contract. Preliminary.
// An unmarked `T` accepts any type, plain or moving, so the body may only move a `T`.
// `T: Copyable` accepts only types that copy, so the body may copy a `T`.
item first<T: Copyable>(items: []T): T -> items[_].* = items[0];
// `-> items[_].*` means: the result points wherever the element points.
// In an arrow, `.*` at the end reaches whatever a value's references point at, and everything those reach in turn:
// the target of a reference, the targets of a structure's reference fields, and nothing for a value without references.
// A plain arrow, such as `-> pair.*`, stays inside the value. It does not follow the references inside it.
// With `T = Point`, the result points nowhere. With `T = *Point`, it points at the element's target. One signature fits both.
val first_corner = first(points.items()); // `Point` copies, so nothing is blocked.
// The full signature of `append` follows the same rule: `append<T>(self: &List<T> -> element.*, ^element: T)`.

// A public signature can only name public fields in an arrow. A private part counts as the whole value.
// An opaque `Map` therefore says `insert(self: &Map<K, V> -> key.*, value.*, ^key: K, ^value: V)`.
// A lookup result then points at every key and value target. That is coarse, but sound.

// An arrow on a `&` parameter describes what the parameter points at, because the parameter's own slot ends with the call.
// So `first -> second.*.*` reads: the `T` behind `first` points wherever the `T` behind `second` points.
item swap<T>(first: &T -> second.*.*, second: &T -> first.*.*): unit = ...;
// The first `.*` follows `second`. The second `.*` reaches whatever the `T` points at, which is nothing if it holds no reference.

// Arrows on a result whose type holds no reference are void. So one signature of `map` fits plain and reference results:
// `map<T, U>(items: []T, transform: *(item: *T) => U -> item.*, allocator: Allocator): List<U> -> items[_], transform.* ! OutOfMemory`
// With `U = int`, the list points nowhere. With `U = text`, it points into the items and into the closure.

// A contract method has no body, so its signature says where its result may point.
// `next(self: &Self): ?Item -> self.*.*` means: wherever the iterator points, but not into the iterator itself.
// So a caller may call `next` again while it keeps an earlier result. A slice iterator fits:
// `next(self: &SliceIterator<T>): ?*T -> self.*.items[_]`. An iterator that hands out references into itself does not fit.

// Realizations

// 1. Matcha needs unsafe code anyway (allocators, C interop).
// 2. So `Box` and `List` are library code, not built-ins.
// 3. Smaller language, and data structures as explicit as in Zig.
// 4. A prototype in `experiments/reference-checker` tests these rules with generated programs.
//    Its FINDINGS.md lists the holes it found and what they changed here.
// 5. Explicit frees and automatic frees are both sound in the prototype. Explicit frees cost 3 to 6% more lines.
//    See `explicit-vs-automatic-frees.md`.
// 6. Matcha accepts "get or insert": return a reference from inside a loop, or else append and return the new element.
//    Rust's current borrow checker rejects the natural code (E0499). A reference is in use only on the paths that read it.
//    See `experiments/readability-test/results/findings.md`.
// 7. The precise rules, grouped by topic with checked examples, are in `reference-rules.md`.

// Left out for now

// 1. A third sign for "the same access as the caller", so that `items` and `mutableItems` are one method.
//    Mojo has this. It can be added later without breaking code.
// 2. Working out `moving` from the fields, so that only root types such as `Box` write the keyword.
//    The explicit keyword is the stricter rule. It can be relaxed later.
// 3. Type parameters as names for the parts of an opaque type: `self { K -> key.*, V -> value.* }`.
//    It makes lookups in opaque containers precise. It can be added later without breaking code.
// 4. Automatic frees for memory (open point 20.1). They only relax rules, so they can be added later
//    without breaking code. Each `free` then stays valid as an early free.
// 5. Arrows on a `*Arena` parameter, for a function that stores a reference to an outside place in the arena.
