// DRAFT from 2026-12-13. This file does not compile. It is a tour of a memory model that is not implemented.
//
// It follows the style of `matcha-compiler/examples/learning-matcha.mt`.
// It builds on `learning-matcha.draft.mt` in this folder and changes it in seven places:
// 1. `slot` is `var` again.
// 2. `moved` parameters become `^` parameters. The call shows `^x` too.
// 3. The alias rule is only as strict as memory safety needs. Several aliases into one value can write.
// 4. A function can return a view into one parameter. The parameter is marked `alias`.
// 5. Arrays with a fixed size, such as `int[3]`.
// 6. Explicit allocators. Each call that allocates takes an `Allocator`.
// 7. Explicit frees. Each value that owns heap memory must be moved exactly once:
//    to a new owner, to a `return`, or to `free`.
//
// The goal is a systems language with explicit allocators and memory safety.
// It needs no garbage collector, no reference counts, no lifetime annotations, and no borrow checker.
//
// The model in one paragraph:
// Everything is a value, and each value has exactly one owner. Memory forms a forest: each owner is the
// root of a tree, and each heap buffer has exactly one pointer to it. A name is a value (`val`), a place
// that can change (`var`), or a view into a place (`alias`). A view never outlives the function that
// made it. Each allocation names its allocator, and each free is visible in the code. The compiler
// checks that each owner is freed exactly once, and that no write frees memory that a view still shows.
//
// Sections:
// 1. Where values live
// 2. `val` and `var`
// 3. Assignment: one rule
// 4. Allocators
// 5. Freeing memory
// 6. Copies
// 7. Parameters: read, `&`, and `^`
// 8. `alias`
// 9. `for` and `match` bindings
// 10. Ranges
// 11. Returning values and views
// 12. Arrays with a fixed size
// 13. Owning pointers
// 14. Open points, each with an example

item { printInt, printString } = import "builtin";
item { Allocator, heap, createPool, copy, free, concat, split, readFile } = import "standard/memory";


// # 1. Where values live

// A value lives where its owner is.
item Point = structure {
    x: int;
    y: int;
};

item Line = structure {
    from: Point;
    to: Point;
};

// The four ints of `line` sit in the stack frame of this code. There is no heap memory.
val line = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };

// The heap holds only data with a size that is not known at compile time:
// the buffer of an array and the bytes of a string.
//
// You read the memory layout from the type:
// - `int`, `boolean`, `Point`, `Line`, `int[3]`: no heap memory. These are plain types.
// - `string`, `T[]`: exactly one heap buffer, owned by the value. These are owning types.
// - A structure with a `string` or `T[]` field: the header is inline, the buffer is on the heap.
//   The structure is an owning type too.


// # 2. `val` and `var`

// `val` names a value. The value and all its parts never change.
val origin = Point { x = 0, y = 0 };
// origin.x = 1; // error: `origin` is a val, so its parts are frozen too

// `var` names a place. You can replace its value and change each part of it.
var cursor = Point { x = 0, y = 0 };
cursor.x = 3;
cursor = Point { x = 7, y = 7 };

// The compiler warns about a `var` that never changes.


// # 3. Assignment: one rule

// An assignment copies the direct bytes of the value.
// If the value owns heap memory, the old name is dead.

// Plain types: the direct bytes are the whole value. Both names stay usable.
val first_point = Point { x = 1, y = 2 };
var second_point = first_point;
second_point.x = 10;
printInt(first_point.x); // Prints 1.

// Owning types: the direct bytes are the header. Two headers for one buffer would mean two owners,
// so the old name dies. This is a move. An assignment never allocates.
//     val second_names = first_names;
//     printInt(first_names.length); // error: `first_names` was moved to `second_names`
//
// An assignment needs no marker for a move, because an assignment always moves.


// # 4. Allocators

// An `Allocator` is a handle: a plain value that names an allocator. It copies freely.
// Each allocator lives until the program ends. There is no `destroy`.
// So a stored handle can never point to a freed allocator, and the compiler needs no check for it.
// `heap` is the general allocator. `createPool` makes another one.
val pool: Allocator = createPool(1024 * 1024);

// An allocator still chooses how it reserves and reuses memory: a pool, a bump allocator that never
// reclaims, a page allocator, or a debug allocator that reports leaks.
// A pool reuses the memory of freed values, for example from one request for the next.
// Giving memory back to the operating system is not possible. See open point 14.4.

// The state of an allocator lives in a global table, never inside a value.
// Zig's `FixedBufferAllocator` over a stack array is not possible: it would be a stored reference
// to memory that something else owns, and it would dangle when that value is freed or moved.
// So a structure that holds an `Allocator` holds only the handle. Freeing the structure does not free the allocator.

// Each call that allocates takes the allocator as a parameter. A reader sees where memory comes from.
val greeting = concat("Hello, ", "Ada", pool);

// The value stores the handle in its header.
// Each later growth and the free use the stored handle, so `free` takes no allocator.
var names: string[] = [] in pool; // `in` is placeholder syntax, see open point 14.2.
defer free(^names);               // Section 5 explains `free` and `defer`.
names.append(^greeting);          // May grow the buffer through `pool`. See open point 14.1.

// A value never changes its allocator. To put a value into another allocator, copy it there.
val backup = copy(names, heap);
defer free(^backup);

// One value can contain parts from different allocators.
// Above, the buffer of `names` comes from `pool`, and each string brings its own handle.

// A function that makes temporary values and a result can take two allocators.
// Zig code does the same with a temporary arena.
// Here `scratch` is a pool that lives forever and reuses the memory of the freed temporary values.
//     item readFirstLine(path: string, scratch: Allocator, result: Allocator): string = ...;

// String literals live in static memory. They have a static handle, and their free does nothing.

// Allocation is library code, so it can fail and return an error union.
// Then each call that can grow must be able to fail too (open point 14.1),
// and an operator cannot allocate, because it cannot return an error (open point 14.2).

// Allocators themselves need raw memory. They are written in an unsafe layer. See open point 14.8.


// # 5. Freeing memory

// Each value of an owning type must be moved exactly once before its scope ends:
// - to a new owner: `val other = names;` or `registry.register(^name);`
// - to the caller: `return names;`
// - to `free`: `free(^names);`
// An owner that reaches the end of its scope without a move is a compile error.
// The compiler inserts no free. It only checks.
item printReport(allocator: Allocator): unit = {
    val lines = split("a,b,c", ",", allocator);
    defer free(^lines);
    printInt(lines.length);
};

// `defer` runs its statement at each exit of the scope: at the end, and at each `return`.
// Several `defer` statements run in reverse order.
// Until the scope ends, `lines` stays usable. The move happens when the `defer` runs.

// `free` is deep. `free(^lines)` frees the buffer of `lines` and the bytes of each element.
// Each part is freed through its own stored handle.

// An early `return` is safe, because each `defer` runs there too.
item readFirstLine(path: string, allocator: Allocator): string = {
    val content = readFile(path, allocator);
    defer free(^content);
    if content.length == 0 {
        return copy("", allocator);
    }

    val lines = split(content, "\n", allocator);
    defer free(^lines);

    return copy(lines[0], allocator); // The caller owns the result and must free it.
};

val first_line = readFirstLine("app.log", heap);
defer free(^first_line);

// An `alias` and an `&` parameter own nothing, so they free nothing.
// A panic stops the process. See open point 14.7.


// # 6. Copies

// A copy of an owning value is an explicit call, and it names the allocator.
// The copy is deep: the header, the buffer, and each buffer that the elements own.
// The cost grows with the size of the value. That is the price of one owner for each value.
val original: int[] = [1, 2, 3] in heap;
defer free(^original);
var changed = copy(original, heap);
defer free(^changed);
changed.append(4);
printInt(original.length); // Prints 3.


// # 7. Parameters: read, `&`, and `^`

// A read parameter is a read-only value. Passing an argument does not copy it and does not move it.
// The compiler can pass a pointer, and the program cannot tell.
item sumNumbers(numbers: int[]): int = {
    var sum = 0;
    for number in numbers {
        sum += number;
    }

    return sum;
};

// A function that changes the value of its caller marks the parameter with `&`.
// The caller passes `&x`, and `x` must be a var. The same marker is in both places.
item stretch(&line: Line): unit = {
    line.to.x += 1;
};

var path = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };
stretch(&path);

// A method that changes its receiver takes `&self`. The call `x.method()` passes `&x` for you.

// A function that keeps its argument marks the parameter with `^`.
// The caller passes `^x`, and `x` is dead after the call. The same marker is in both places.
item Registry = structure {
    users: string[];

    item register(&self: Registry, ^user: string): unit = {
        self.users.append(^user);
    };
};

var registry = Registry { users = [] in heap };
defer free(^registry);
val admin_name = copy("Ada", heap);
registry.register(^admin_name);
// printString(admin_name); // error: `admin_name` was moved into `register`
registry.register(copy("Grace", heap)); // A temporary has no name, so it needs no marker.

// A plain call borrows, so a move at a call is the exception. That is why it has a marker.
// An assignment always moves, so it needs none.

// The three parameter forms:
// - `user: string` reads.
// - `&user: string` changes the caller's value.
// - `^user: string` keeps the value.
// Mojo uses `x^` for the same idea. Hylo names the mode `sink`.

// In one call, a place passed with `&` must not overlap any other argument.
// The callee trusts that its read parameters do not change during the call.
// The check sees through aliases and views. An alias counts as its place, and a view from
// section 11 counts as its whole argument:
//     alias first_task = board.task(0);
//     merge(&first_task, board); // error: `first_task` is inside `board`
item addInto(&target: int[], source: int[]): unit = {
    for number in source {
        target.append(number);
    }
};

var totals: int[] = [1, 2] in heap;
defer free(^totals);
// addInto(&totals, totals); // error: `totals` is passed with `&` and as a second argument

// Two different fields cannot overlap, so `f(&path.from, &path.to)` is legal.
// The compiler cannot prove that two indexes differ, so `swap(&totals[0], &totals[1])` is an error.
totals.swap(0, 1);


// # 8. `alias`

// An alias is a second name for a place. No copy happens.
// A write through the alias is a write to the place.
item Task = structure {
    name: string;
    done: boolean;
    dependencies: int[]; // indexes into `Project.tasks`
};

item Project = structure {
    tasks: Task[];
};

var project = Project {
    tasks = [
        .{ name = "Design", done = false, dependencies = [] in heap },
        .{ name = "Build", done = false, dependencies = [0] in heap },
    ] in heap,
};
defer free(^project);

alias task = project.tasks[0];
task.done = true;
// `project.tasks[0].done` is now true.

// An alias points to a slot. The alias only breaks when the memory of that slot is freed,
// moved, or reused for another type. Overwriting bytes in place is always safe.
// That gives the alias rule. While an alias is in use:
// 1. A write to a place is an error if a heap buffer or a union payload lies on the path
//    from that place down to the alias. Fields of a structure and elements of a fixed array are
//    inline, so they do not count. Passing `&x` and calling a changing method are writes to `x`.
// 2. Moving a place out is an error if that place is the place of the alias or contains it.
// 3. `tasks[i]` and `tasks[j]` count as the same place, because the compiler cannot tell them apart.
// Reads are always allowed, through any name.

// Several aliases can write. Two indexes can name the same element, and that is fine.
alias first = project.tasks[0];
alias second = project.tasks[1];
first.done = true;
second.done = true;
project.tasks[1].done = false; // OK: writes bytes inside the buffer. The buffer stays.

// A write that can move or free memory under an alias is an error.
// project.tasks.append(...); // error: `first` and `second` sit in the buffer of `project.tasks`

// The compiler judges a write by its full target, not by the name it starts from.
var segment = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };
alias start = segment.from;
segment.to.x = 3;   // OK: a different part
segment.from.x = 3; // OK: below `start`, and inline
segment = Line { from = .{ x = 1, y = 1 }, to = .{ x = 2, y = 2 } };
// OK: `start` is inline in `segment`, so its slot stays valid. `start.x` is now 1.

// With a heap buffer between, the same kind of write is an error.
alias first_dependency = first.dependencies[0];
// second.dependencies.append(3);
// error: if both indexes are equal, `append` can move the buffer that holds `first_dependency`
// free(^project); // error: moves out a place that contains live aliases

// An alias can only change what it shows through a write in the same function.
// It cannot be a structure field, it cannot be stored, and it cannot be passed on.
// So each change that an alias shows is visible in the same function.
// An alias of a var can write. An alias of a val is read-only.
// Each alias ends after its last use.

// An alias owns nothing, so it can never become an owner.
// `free(^task.name)` and `registry.register(^task.name)` are errors: they would free bytes that
// `project` still owns. To keep the value, copy it.

// What an alias is when the program runs:
// - A pointer to its slot. It is never a cached copy of the header in the slot.
// - Its indexes are evaluated once, when the alias is created. A later change of `i` does not move it.
// - It cannot be bound to another place.
// - It is created from exactly one place. `alias t = if c { a } else { b }` is an error.
// - An index into a range counts as an index into the original array:
//   with `alias pair = names[0..2]`, the place `pair[0]` counts as `names[_]`.


// # 9. `for` and `match` bindings

// A `for` or `match` binding is an alias for the element or the payload. It is not a copy.
// It can write when the subject is a var.
var points: Point[] = [.{ x = 1, y = 1 }, .{ x = 2, y = 2 }] in heap;
defer free(^points);
for point in points {
    point.x *= 10; // Changes the element in `points`.
    // points.append(point); // error: the buffer of `points` holds `point`
}

// A loop creates one alias for each element. It is not an alias for the whole array.
// So two nested loops over one array can both write.
for outer in points {
    for inner in points {
        outer.x += inner.y;
    }
}

item Size = structure {
    width: int;
    height: int;
};

item Shape = union {
    Empty,
    Square: int,
    Rectangle: Size,
};

var shape: Shape = .Rectangle(.{ width = 3, height = 4 });
match shape {
    .Rectangle(size) => {
        size.width *= 2; // Changes the payload of `shape`.
        // shape = .Empty; // error: changes the case of the union that holds `size`
    },
    .Square(side) => {},
    .Empty => {},
};


// # 10. Ranges

// A range of a string or an array is a place. `alias` and `&` work on it, with the same rule.
// No bytes are copied.
val row = "Hamburg;12.0";
alias station = row[0..7];
printString(station); // Prints "Hamburg".

// A range cannot be a structure field. To keep a position, store the indexes.
item Span = structure {
    start: int;
    end: int;
};


// # 11. Returning values and views

// A function can create a value and return it. The return moves the value to the caller.
// Only the header moves. The caller owns the value and must free it.
item createGreetings(allocator: Allocator): string[] = {
    var greetings: string[] = [] in allocator;
    greetings.append(copy("hello", allocator));
    greetings.append(copy("moin", allocator));

    return greetings;
};

val greetings = createGreetings(heap);
defer free(^greetings);

// A function can also return a view into one parameter. The parameter is marked `alias`.
item findFirstWord(alias text: string): string = {
    var end = 0;
    while end < text.length and text.getByteAt(end) != 32 : end += 1 {}

    return text[0..end];
};

// `alias &` gives a view that can write.
item Board = structure {
    tasks: Task[];

    item task(alias &self: Board, index: int): Task = self.tasks[index];
};

// The caller binds the result with `alias`, so a reader sees that no copy happens.
val sentence = "hello world";
alias word = findFirstWord(sentence);
printString(word); // Prints "hello".

// The rules:
// 1. At most one parameter is marked `alias`. With one source, no lifetime annotations are needed.
// 2. The function returns a place inside that parameter, such as `text[0..end]` or `self.tasks[index]`.
//    It cannot return a local or another parameter.
//    It can return the result of another such call on that parameter.
// 3. The caller does not know where inside the argument the view points.
//    So while the view is in use, each write to the argument or its parts is an error. Reads are fine.
// 4. The argument must live longer than the view. With a temporary argument, the view can only be
//    used in the same statement: `printString(findFirstWord(readLine(heap)))` is OK, but
//    `alias w = findFirstWord(readLine(heap))` is an error.
// 5. With `alias &`, the argument must be a var, as for `&`.
// 6. A view counts as an alias at its argument, with an unknown path below it.
//    The unknown part counts as crossing a heap buffer. Rule 3 follows from this.
// 7. A view can only be bound with `alias`, passed as an argument, or copied.
//    `val word = findFirstWord(sentence)` is an error: `word` would own bytes that `sentence` owns.
// 8. In the function, the returned view counts as a live alias while each `defer` runs.
//    Otherwise a `defer` could move memory after the view was made:
//        item firstTask(alias &self: Project): Task = {
//            defer self.tasks.append(...); // error: the returned view sits in this buffer
//            return self.tasks[0];
//        };
//
// The function returns a pointer, or a pointer and a length for a range.
// This is Hylo's subscripts in the form of a function. Hylo needs coroutines (`yield`), because a
// subscript can compute a temporary value. Here a view can only show a place that already exists.

// To keep the result, copy it.
val owned_word = copy(findFirstWord(sentence), heap);
defer free(^owned_word);


// # 12. Arrays with a fixed size

// `int[3]` has exactly three elements. They sit inline, so the array needs no allocator.
// An array with a fixed size of plain elements is a plain type: an assignment copies it.
val color: int[3] = [230, 255, 0];
var brighter = color;
brighter[2] = 40;
printInt(color[2]); // Prints 0.

// `_` lets the compiler count the elements.
val primes: int[_] = [2, 3, 5, 7]; // The type is int[4].

// `[value; count]` repeats one value. Matcha has no zero values, so this fills a large array.
val buffer: int[256] = [0; 256];

// `int[3][4]` is an array of four `int[3]`. Type modifiers read from right to left.

// A fixed array can be passed where a read or `alias` parameter has type `int[]`.
// The function sees it as a range. An `&` parameter of type `int[]` does not accept it,
// because the function could change its length.
printInt(sumNumbers(primes));

// A fixed array maps to a C array, so C interop can use it directly.


// # 13. Owning pointers

// An array value has a pointer inside, but it is not a reference.
// A reference is a second path to data that something else owns.
// An owning pointer is the only path to its data, and it is the owner.
// The precise rule is: nothing stores a pointer to data that something else owns.

// A type that contains itself needs an owning pointer for the inner value.
// An array works today. `Heap<T>` holds exactly one value on the heap. It needs generics.
// `Heap(^value, allocator)` allocates one cell. `Heap<T>` moves, and `free` frees it.
// The optional type `T?` and `none` are planned and not designed.
//     item Node = structure {
//         value: int;
//         left: Heap<Node>?;
//         right: Heap<Node>?;
//     };
item Folder = structure {
    name: string;
    children: Folder[];
};


// # 14. Open points

// Each point has an example of the problem and the options. Syntax in the options is a placeholder.

// ## 14.1 Growth allocates without showing it

// `names.append(^greeting)` can grow the buffer through the stored handle. The call does not show it.
// Option A: accept it. The allocator was named when the value was created.
// Option B: each call that can grow takes the allocator, as in Zig: `names.append(pool, ^greeting)`.
//     A runtime check makes sure that it matches the stored handle.
// Option B is more explicit and noisier.

// ## 14.2 Operators and literals that allocate

// `a + b` for strings, `[1, 2, 3]`, and `.{ ..user }` all allocate, and none of them has a place for an allocator.
// Option A: no allocating operators. Write `concat(a, b, allocator)` and `copy(...)`.
// Option B: a suffix for the allocator, as this file uses: `[1, 2, 3] in pool`.
// String literals: they live in static memory. Must a `val` that holds a literal be freed?
//     Option A: yes, and the free does nothing. Option B: the compiler knows the static handle and needs no free.

// ## 14.3 Overwriting a value that owns heap memory

// With explicit frees, each of these drops the old value without a move:
//     task.name = copy("Review", heap); // drops the old name
//     project.tasks[1] = newTask;       // drops the old task
//     shape = .Empty;                   // drops the old payload, if it owns heap memory
// Option A: forbid it. Use a function that puts a new value in and gives the old one back:
//     free(replace(&task.name, copy("Review", heap)));
// Option B: an assignment frees the old value first. That is a small, local exception to explicit frees.
// This point decides whether the model feels good or tiring. A paper port of the
// 1 billion row challenge implementation would show the cost.

// ## 14.4 Arenas and explicit frees

// In Zig, an arena is freed at once: one arena for each request, with no single frees.
// That conflicts with explicit frees, where each value must be moved exactly once.
// A value from an arena also must not move to a place that lives longer than the arena,
// and a `^` parameter could store it anywhere.
//     arena scratch {
//         val lines = split(content, "\n", scratch);
//         total += lines.length;
//     } // Frees all of `scratch` at once.
//
// Option A: no arenas, as section 4 says. Allocators live forever, and pools reuse freed memory.
//     Fully static. It loses freeing at once and giving memory back to the operating system.
// Option B: arenas with a runtime check. The arena counts its live values, and its end panics if the count is not 0.
//     Memory stays safe, but an error that should be a compile error appears at run time.
// Option C: values from an arena act like views. They need no free, because the arena frees them.
//     They cannot leave the scope of the arena, and a function that returns one marks its allocator
//     parameter, as `alias` marks a parameter for a returned view. The same rule would allow an
//     allocator over a stack array. This is region typing, which is close to lifetimes.
// Option A is the current choice. Option C is the only form that keeps both arenas and compile-time safety.

// ## 14.5 Resources with only plain fields

// This structure has only plain fields, so it is a plain type and copies.
item File = structure {
    descriptor: int;
};
// val log = openFile("app.log");
// val same_log = log;   // A plain copy. Two names stand for one open file.
// close(^log);
// close(^same_log);     // A second close.
// Option A: a marker that makes a structure an owning type, for example `owning structure`.
//     Then `File` moves, `copy` refuses it, and `close(^file)` must happen exactly once.
// Option B: a library type for a resource handle, for example `descriptor: Resource<int>`. It needs generics.

// ## 14.6 Plain or owning depends on the fields

// Add a `string` field to `Point`, and `Point` becomes an owning type.
// Then each `val b = a; use(a)` is an error, and each `Point` needs a free.
// The compiler catches each case, but a small change breaks distant code.
// Option A: accept it.
// Option B: a type declares that it is plain, and a field that owns heap memory is then an error at the declaration.

// ## 14.7 Panics

// A panic skips each `defer` and each `free`.
// Option A: a panic stops the process. The operating system takes back the memory.
// Option B: a panic unwinds the stack and runs each `defer`. Necessary if a program can recover from a panic.
// Option A is suggested.

// ## 14.8 The unsafe layer

// Allocators need raw memory and raw pointers. C interop needs them too.
// Something like an `unsafe` block or an `unsafe` module is needed. The safe model is built on top.
// The safety promise then means "safe outside unsafe code", as in Rust.

// ## 14.9 Threads

// Memory safety also means no data races.
// Moving a value into a thread is already safe: the value has one owner, and an alias cannot leave its function.
// Shared state between threads is open.
// Option A: threads get only moved values and copies, and talk through queues.
// Option B: a lock type in the library that owns a value and gives out one `&` access at a time.
//     Several threads must hold the lock itself. That needs a shared type in the unsafe layer.

// ## 14.10 Closures

// A closure that uses a var of its surroundings keeps a reference to that var.
// Option A: a closure captures by move or by copy only.
// Option B: a closure that captures a var is local, like an alias. It cannot be stored or returned.
// A closure that can write a var has the same hole as 14.14: a call does not show the write.

// ## 14.11 `copy` for each type

// `copy` must work for each type that can be copied. That is a generic function.
// Option A: a compiler intrinsic in `standard/memory`, until generics exist.
// Option B: each type writes its own copy function.

// ## 14.12 Moving a part out of a value

// val first_name = project.tasks[0].name; // Moves the string out. What is in the element after this line?
// Option A: forbid it. Use `alias`, `copy`, or `replace`.
// Option B: allow a move out of a field. The value is partly dead until the field gets a new value.
//     A move out of an array element stays forbidden.

// ## 14.13 Functions over fixed arrays of any length

// `item sum(numbers: int[3])` takes only length 3. Section 12 lets a fixed array be passed as a range.
// Generics over the length, `int[N]`, can come later.

// ## 14.14 Writes to top-level vars

// A function can write a top-level var without an `&` at the call.
// Then neither the alias rule nor the overlap rule sees the write. This breaks memory safety.
//     var all_points: Point[] = [] in heap; // top level
//     item grow(): unit = { all_points.append(.{ x = 0, y = 0 }); };
//     for point in all_points {
//         grow();      // can move the buffer
//         point.x = 1; // writes to freed memory
//     }
// Option A: functions cannot write top-level vars. State goes through parameters.
// Option B: a function declares which top-level vars it writes. A call counts as a write to each of them.
// Option C: a runtime check, as Swift does for global variables.

// ## 14.15 Indexes that differ for sure

// The compiler treats each index as possibly equal to each other index. That is safe but sometimes too strict:
//     alias cell = grid[0][0];
//     grid[1].append(5); // error, but `grid[1]` can never be `grid[0]`
// Option A: accept it.
// Option B: two different constant indexes count as different places.


// Unchanged from `learning-matcha.draft.mt`: shared state without shared references (section 14 there).
// Unchanged from `proposal.md`: opaque structures, equality by contents, no zero values, and spread.
