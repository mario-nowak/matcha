// DRAFT from 2026-12-15. This file does not compile. It is a tour of a memory model that is not implemented.
//
// It follows the style of `matcha-compiler/examples/learning-matcha.mt`.
// It replaces the version from 2026-12-13 and builds on `learning-matcha.draft.mt` in this folder.
// The changes against that first draft:
// 1. `slot` is `var` again.
// 2. `moved` parameters become `^` parameters, and the call shows `^x` too.
// 3. The alias rule is only as strict as memory safety needs. Several aliases into one value can write.
// 4. Plain and owning types are declared: `structure` copies, `owning structure` moves.
// 5. Explicit allocators. Each call that allocates takes an `Allocator`, and a literal never allocates.
// 6. Memory is freed automatically. Resources such as files, and futures, must be consumed explicitly.
// 7. Arrays come in three types: `int[3]` (fixed), `int[]` (a range), and `List<int>` (growable).
// 8. Text comes in two types: `text` (a view) and `String` (growable). There is no `+` for text at run time.
// 9. Functions can return aliases. Alias structures group aliases. Generators feed `for` loops.
// 10. Closures capture by copy, by move, or as an alias. That decides what a closure may do.
// 11. Errors follow `docs/feature-designs/error-handling/proposal.md`, with owning errors and `errdefer`.
// 12. Input and output only through an `Io` handle, which `main` gets in a `System`.
//
// The goal is a systems language with explicit allocators and memory safety.
// It needs no garbage collector, no reference counts, no lifetime annotations, and no borrow checker.
//
// The model in one paragraph:
// Everything is a value, and each value has exactly one owner. Memory forms a forest: each owner is the
// root of a tree, and each heap buffer has exactly one pointer to it. A name is a value (`val`), a place
// that can change (`var`), or a second name for a place (`alias`). An alias never outlives the places
// it names. Each allocation names its allocator. Memory is freed automatically when its owner's scope ends,
// and each resource, such as a file, is closed explicitly. The compiler checks that each resource is consumed
// exactly once, and that no write frees memory that an alias still shows.
//
// Four rules carry most of the model:
// 1. One owner for each value.
// 2. One alias rule: no write may free, move, or change the type of memory that a live alias points into.
// 3. One linear rule: each resource and each future is consumed exactly once, on every path.
// 4. Plain handles for things that never die: `Allocator`, `Io`, and `System`.
//
// Sections:
// 1. Where values live
// 2. `val` and `var`
// 3. Plain and owning types
// 4. Allocators
// 5. Arrays and lists
// 6. Text
// 7. Destroying values
// 8. Copies and assignments
// 9. Parameters: read, `&`, and `^`
// 10. `alias`
// 11. `for` and `match` bindings
// 12. Ranges
// 13. Returning values and aliases
// 14. Alias structures
// 15. Generators
// 16. Closures
// 17. Errors
// 18. Owning pointers
// 19. Input, output, and the system
// 20. Open points
//
// To keep the examples short, `print` and `printInt` write to standard output without a handle.
// Section 19 shows the real form. Top-level code runs as if inside a function that returns
// `! OutOfMemory`, so `try` works there.

item { print, printInt } = import "builtin";
item { Allocator, heap, createPool, copy, replace, OutOfMemory } = import "standard/memory";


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
// the buffer of a `List` and the bytes of a `String`.
// A literal is never on the heap. `[1, 2, 3]` and `"hello"` are part of the program itself.


// # 2. `val` and `var`

// `val` names a value. The value and all its parts never change.
val origin = Point { x = 0, y = 0 };
// origin.x = 1; // error: `origin` is a val, so its parts are frozen too

// `var` names a place. You can replace its value and change each part of it.
var cursor = Point { x = 0, y = 0 };
cursor.x = 3;
cursor = Point { x = 7, y = 7 };

// The compiler warns about a `var` that never changes.


// # 3. Plain and owning types

// A `structure` is plain. All its fields are plain, and an assignment copies it. Both names stay usable.
val first_point = Point { x = 1, y = 2 };
var second_point = first_point;
second_point.x = 10;
printInt(first_point.x); // Prints 1.

// An `owning structure` may hold values that own heap memory. An assignment moves it: only the header
// is copied, and the old name is dead. Two headers for one buffer would mean two owners.
item Station = owning structure {
    name: String;
    temperatures: List<int>;
    count: int;
};
//     val second_station = first_station;
//     print(first_station.name); // error: `first_station` was moved to `second_station`

// The declaration decides, never the fields alone. If you want the capability, you spell it:
// - A `String` field in a plain `structure` is an error at the declaration.
// - An `owning structure` with only plain fields still moves. That is how resources work:
//       item File = opaque owning structure { descriptor: int; };
//   A `File` cannot be copied silently, and it must be closed exactly once (section 19).
// Unions and error sets follow the same rule: `union` and `owning union`, `error` and `owning error`.

// The built-in types:
// - Plain: `int`, `boolean`, `byte`, fixed arrays of plain values such as `int[3]`, and the handles
//   `Allocator`, `Io`, and `System`.
// - Owning: `List<T>`, `String`, `Heap<T>`, and each `owning` type.
// - Alias types, which only live as aliases: `int[]`, `text`, and each `alias structure` (sections 12 and 14).

// An assignment never allocates. If the target holds memory, its old value is destroyed first (section 8).
// An assignment needs no marker for a move, because an assignment of an owner always moves.


// # 4. Allocators

// An `Allocator` is a handle: a plain value that names an allocator. It copies freely.
// Each allocator lives until the program ends. There is no `destroy`.
// So a stored handle can never point to a freed allocator, and the compiler needs no check for it.
// A handle can be plain only because the thing that it names never dies.
// `heap` is the general allocator. `createPool` makes another one.
val pool: Allocator = createPool(1024 * 1024);

// An allocator chooses how it reserves and reuses memory: a pool, a bump allocator that never reclaims,
// a page allocator, or a debug allocator that reports leaks.
// A pool reuses the memory of freed values, for example from one request for the next.
// Giving memory back to the operating system is not possible. See open point 20.2.

// The state of an allocator lives in a global table, never inside a value.
// Zig's `FixedBufferAllocator` over a stack array is not possible: it would be a stored reference
// to memory that something else owns.

// Each call that allocates takes the allocator, so a reader sees where memory comes from.
// Allocation can fail, so each such call can return the error `OutOfMemory` (section 17).
val greeting = try String("Hello, Ada", pool);

// A value stores the handle of the allocator that made its current buffer.
// Destroying the value uses the stored handle, so it can never use the wrong allocator.

// A function that makes temporary values and a result can take two allocators.
// Here `scratch` is a pool that lives forever and reuses the memory of the freed temporary values.
//     item readFirstLine(path: text, scratch: Allocator, result: Allocator): String ! ReadError = ...;

// Allocators themselves need raw memory. They are written in an unsafe layer. See open point 20.5.


// # 5. Arrays and lists

// Arrays come in three types:
// - `int[3]`: a fixed array. Its elements sit inline, and it needs no allocator.
// - `int[]`: a range. An alias into the elements of any array. It owns nothing.
// - `List<int>`: a growable array. It owns a buffer on the heap.

// A literal is always a fixed array. The compiler counts the elements.
val color = [230, 255, 0];       // int[3]
var brighter = color;            // A fixed array of plain values is plain: an assignment copies it.
brighter[2] = 40;
printInt(color[2]);              // Prints 0.

// `[value; count]` repeats one value. Matcha has no zero values, so this fills a fixed array.
val zeros: int[256] = [0; 256];
// `int[3][4]` is an array of four `int[3]`. Type modifiers read from right to left.

// A read parameter of type `int[]` accepts a fixed array, a `List`, or a range, without a copy.
item sumNumbers(numbers: int[]): int = {
    var sum = 0;
    for number in numbers {
        sum += number;
    }

    return sum;
};

printInt(sumNumbers([2, 3, 5, 7])); // A literal as a range: nothing is allocated.

// A `List` starts empty, or comes from a call that names the allocator.
// An empty `[]` with the type `List<T>` allocates nothing, because it has no buffer yet.
var primes: List<int> = [];
try primes.appendAll([2, 3, 5, 7], pool);
try primes.append(11, pool);

var slots: List<int> = [];
try slots.resize(16384, 0, pool);  // Fills with one value.

val squares = try List.of([1, 4, 9], pool);  // From a literal in one call.

// Each method that can grow takes the allocator as its last argument. A method that cannot grow takes none.
try primes.insert(0, 1, pool);
try primes.reserve(100, pool);     // Makes room for 100 more elements at once.
primes.swap(0, 1);                 // Cannot grow: no allocator.
val largest = primes.pop();        // Cannot grow: no allocator.

// Growth uses the allocator that the call gives. It makes the new buffer there, frees the old buffer
// through the stored handle, and stores the new handle. So switching allocators is safe:
//     try list.append(first, pool_a);   // The buffer comes from `pool_a`.
//     try list.append(second, pool_b);  // Room left: no growth, and `pool_b` is not used.
//     try list.append(third, pool_b);   // Growth: the new buffer comes from `pool_b`. The old one is freed through `pool_a`.
//     // When `list` is destroyed, its buffer is freed through `pool_b`.
// The list moves to the new allocator at its next growth. Each buffer is freed through the allocator that made it.
// Zig's `ArrayList` takes the allocator in each call too, but stores none. There a switch is undefined behavior.

// A fixed array maps to a C array, so C interop can use it directly.


// # 6. Text

// Text comes in two types, like arrays:
// - `text`: a view of valid UTF-8 text. It owns nothing. A literal and each range of text is a `text`.
// - `String`: growable text that owns a buffer on the heap. It is always valid UTF-8.
// Raw bytes that are not text are a `byte[]` or a `List<byte>`.

// A literal is a `text` in static memory. Static memory lives as long as the program, so a literal
// can be bound with `val`, passed anywhere, and returned from any function. Nothing frees it.
val title = "Report";

// A read parameter of type `text` accepts a literal, a `String`, or a range, without a copy.
item greet(name: text): unit = {
    print("Hello, ");
    print(name);
};
greet("Ada");
greet(greeting);                  // `greeting` is a String from section 4.

// A `String` comes from a call that names the allocator.
var report = String.empty();      // Allocates nothing yet.
try report.append("Total: ", pool);
try report.appendInt(42, pool);
print(report);

// There is no `+` for text at run time. An operator has no place for an allocator, and it cannot fail.
// `++` joins literals at compile time, as in Zig: `val banner = "Matcha " ++ "systems";`

// An owning field needs a `String`, so a literal must be copied there:
//     val task = Task { name = try String("Design", pool), done = false };

// Reading fills a `String` that already has room. Section 19 shows `file.readInto(&buffer, io)`.
// The bytes are checked for valid UTF-8 when they enter the string, once for each read, not for each line.
var buffer = try String.withCapacity(4096, pool);

// A range of text must not cut a character in half. Creating a range checks one byte at each edge.
// Ranges that split at ASCII characters such as ';' or a newline always pass.


// # 7. Destroying values

// Memory is freed automatically. An owner is destroyed at the end of its scope, unless it was moved:
// to a new owner, to the caller with `return`, or into a `^` parameter. There is no `free`.
// The compiler inserts each destroy. It knows on each path whether an owner has moved, so no flag at run time is needed.
item printTotal(total: int, allocator: Allocator): unit ! OutOfMemory = {
    var line = String.empty();
    try line.append("Total: ", allocator);
    try line.appendInt(total, allocator);   // on error: `line` is destroyed, then the error returns
    print(line);
};                                          // `line` is destroyed here

// Destroying a value destroys its parts, each buffer through its own stored handle.
// The compiler generates the destroy method of each type from its fields. A type can write its own,
// for example an opaque hash map that frees its private buckets. Then lists and structures that contain it
// are destroyed the same way. To free memory early, end a scope early: put the value into an inner block.

// Resources are different. A resource is an `opaque owning` type whose cleanup has effects and can fail,
// such as a file, a network connection, or a database connection. It must be consumed explicitly,
// on each path, by one of its own methods:
//     var file = try system.io.openFile("app.log");
//     defer file.close(system.io);
// Forgetting it is a compile error. Futures (section 19) follow the same rule.
// An opaque type controls its whole lifetime:
// - Creation: only its constructor creates a value, so each value starts valid.
// - Cleanup: only its own methods can consume a resource, so cleanup such as `close` cannot be skipped.

// `defer` runs its statement at each exit of the scope: at the end, at each `return`, and at each `try`
// that returns an error. Several `defer` statements run in reverse order.
// `errdefer` runs only at an error exit (section 17).

// Where branches join, each resource must be in the same state on every path: alive on all, or consumed on all.
//     if is_finished {
//         file.close(io);
//     } else {
//         queue.push(^file);   // Without one of the two: error, `file` is consumed in one branch only.
//     }
// Memory needs no such rule: the compiler destroys an owner at the end of each branch where it is still alive.
// A resource with a pending `defer` cannot be moved anywhere else.

// A collection of resources lives inside an opaque wrapper with its own consuming method, such as
// `FileList.closeAll(io)`. Inside the wrapper's module, `forget(^files)` may drop the list without
// consuming each element. The author of the wrapper takes responsibility there. See open point 20.16, option D.

// Destructuring takes an owner apart in one step. The old name is dead, and each named field is a new owner.
//     val .{ file, .. } = log;  // `log` is dead after this line. Its other fields are destroyed.
// `..` may skip fields that are destroyed automatically, but never a resource.
// Destructuring works only on an owner: a `val`, a `var`, or a `^` parameter.
// A single field cannot be moved out on its own. See open point 20.6.

// An alias and an `&` parameter own nothing, so they destroy nothing.
// A panic stops the process. Nothing is destroyed, and the operating system takes everything back.


// # 8. Copies and assignments

// A copy of an owner is an explicit call that names the allocator. The copy is deep:
// the header, the buffer, and each buffer that the elements own.
var changed = try copy(primes, pool);
try changed.append(13, pool);
printInt(primes.length); // Unchanged.

// An assignment to a place that holds memory destroys the old value first:
//     station.name = try String("Review", pool);
// `replace` gives the old value back instead, for when you keep it:
//     val previous = replace(&station.name, ^name);
// A `String` can also change in place, which reuses its buffer:
//     try station.name.set("Review", pool);
// A place that holds a resource cannot be assigned, because the old resource would be dropped without its cleanup.
// Use `replace`, and consume the old resource.

// Spread builds a new value and moves the source in. An overridden field is destroyed, so it may not be a resource:
//     val counted = .{ ..^station, count = 3 };  // `station` is dead after this line.


// # 9. Parameters: read, `&`, and `^`

// A read parameter is a read-only value. Passing an argument does not copy it and does not move it.
// The compiler can pass a pointer, and the program cannot tell. A read parameter is a view in disguise,
// so it can take an alias, a range, or a literal.

// A function that changes the value of its caller marks the parameter with `&`.
// The caller passes `&x`, and `x` must be a var. The same marker is in both places.
item stretch(&line: Line): unit = {
    line.to.x += 1;
};

var path = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };
stretch(&path);

// A function that keeps its argument marks the parameter with `^`.
// The caller passes `^x`, and `x` is dead after the call. The same marker is in both places.
item Registry = owning structure {
    users: List<String>;

    item register(&self: Registry, ^user: String, allocator: Allocator): unit ! OutOfMemory = {
        try self.users.append(^user, allocator);
    };
};

var registry = Registry { users = [] };
val admin_name = try String("Ada", pool);
try registry.register(^admin_name, pool);
// print(admin_name); // error: `admin_name` was moved into `register`
try registry.register(try String("Grace", pool), pool); // A temporary has no name, so it needs no marker.

// A plain call borrows, so a move at a call is the exception. That is why it has a marker.
// An assignment always moves, so it needs none.

// A method that changes its receiver takes `&self`. The call `x.method()` passes `&x` without a marker.
// A method that keeps its receiver takes `^self`. The call `x.method()` moves `x` without a marker too.
//     reader.close(system); // `reader` is dead after this line.

// The three parameter forms:
// - `user: text` reads.
// - `&user: String` changes the caller's value.
// - `^user: String` keeps the value.
// Mojo uses `x^` for the same idea. Hylo names the mode `sink`.

// In one call, a place passed with `&` must not overlap any other argument.
// The callee trusts that its read parameters do not change during the call.
// The check sees through aliases, returned aliases, alias structures, and closures.
item addInto(&target: List<int>, source: int[], allocator: Allocator): unit ! OutOfMemory = {
    for number in source {
        try target.append(number, allocator);
    }
};
// try addInto(&primes, primes, pool); // error: `primes` is passed with `&` and as a second argument

// Two different fields cannot overlap, so `f(&path.from, &path.to)` is legal.
// The compiler cannot prove that two indexes differ, so `swap(&primes[0], &primes[1])` is an error.
// The list has a method for that case: `primes.swap(0, 1)`.


// # 10. `alias`

// An alias is a second name for a place. No copy happens.
// A write through the alias is a write to the place.
item Task = owning structure {
    name: String;
    done: boolean;
    dependencies: List<int>; // indexes into `Project.tasks`
};

item Project = owning structure {
    tasks: List<Task>;
};

var project = Project { tasks = [] };
try project.tasks.append(.{ name = try String("Design", pool), done = false, dependencies = [] }, pool);
try project.tasks.append(.{ name = try String("Build", pool), done = false, dependencies = try List.of([0], pool) }, pool);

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
// try project.tasks.append(...); // error: `first` and `second` sit in the buffer of `project.tasks`

// The compiler judges a write by its full target, not by the name it starts from.
var segment = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };
alias start = segment.from;
segment.to.x = 3;   // OK: a different part
segment.from.x = 3; // OK: below `start`, and inline
segment = Line { from = .{ x = 1, y = 1 }, to = .{ x = 2, y = 2 } };
// OK: `start` is inline in `segment`, so its slot stays valid. `start.x` is now 1.

// With a heap buffer between, the same kind of write is an error.
alias first_dependency = first.dependencies[0];
// try second.dependencies.append(3, pool);
// error: if both indexes are equal, `append` can move the buffer that holds `first_dependency`
// val moved_project = project; // error: moves out a place that contains live aliases

// An alias cannot be a field of a normal structure and it cannot be stored. It can be passed as an argument,
// and it leaves a function only as a returned alias (section 13), which locks the arguments.
// So each change that an alias shows is visible in the same function or marked with `&` at a call.
// An alias of a var can write. An alias of a val is read-only. Each alias ends after its last use.

// An alias owns nothing, so it can never become an owner.
// `registry.register(^task.name, pool)` is an error: it would move bytes that `project` still owns.
// To keep the value, copy it.

// What an alias is when the program runs:
// - A pointer to its slot. It is never a cached copy of the header in the slot.
// - Its indexes are evaluated once, when the alias is created. A later change of `i` does not move it.
// - It cannot be bound to another place.
// - It is created from exactly one place. `alias t = if c { a } else { b }` is an error.
// - An index into a range counts as an index into the original array:
//   with `alias pair = names[0..2]`, the place `pair[0]` counts as `names[_]`.


// # 11. `for` and `match` bindings

// A `for` or `match` binding is an alias for the element or the payload. It is not a copy.
// It can write when the subject is a var.
var points: List<Point> = [];
try points.appendAll([.{ x = 1, y = 1 }, .{ x = 2, y = 2 }], pool);
for point in points {
    point.x *= 10; // Changes the element in `points`.
    // try points.append(point, pool); // error: the buffer of `points` holds `point`
}

// A loop creates one alias for each element. It is not an alias for the whole list.
// So two nested loops over one list can both write.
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

// A `match` on an owner that is not a place, such as a function result, takes it apart.
// Each arm gets the payload as an owner and must consume it, the same as destructuring.
//     match parseValue(input, pool) {
//         .Text(value) => try members.append(^value, pool), // `value` is a String
//         else => ...,
//     };


// # 12. Ranges

// A range is an alias for a run of neighboring elements. `alias` and `&` work on it, with the same rule.
// No bytes are copied. A range of a `List<int>` is an `int[]`, and a range of text is a `text`.
val row = "Hamburg;12.0";
alias station_name = row[0..7];
print(station_name); // Prints "Hamburg".

// `&` on a range writes into elements that already exist, so it never allocates:
//     val count = try file.read(&bytes[filled..bytes.length], io);

// A range cannot be a field of a normal structure. To keep a position there, store the indexes.
// An alias structure (section 14) can hold a range.
item Span = structure {
    start: int;
    end: int;
};


// # 13. Returning values and aliases

// A function can create a value and return it. The return moves the value to the caller.
// Only the header moves. The caller owns the value.
item createGreetings(allocator: Allocator): List<String> ! OutOfMemory = {
    var greetings: List<String> = [];
    try greetings.append(try String("hello", allocator), allocator);
    try greetings.append(try String("moin", allocator), allocator);

    return greetings;
};

val greetings = try createGreetings(pool);

// A function can also return an alias into its parameters. The return type starts with `alias`.
item findFirstWord(content: text): alias text = {
    var end = 0;
    while end < content.length and content.getByteAt(end) != 32 : end += 1 {}

    return content[0..end];
};

// From an `&` parameter, the returned alias can write.
item Board = owning structure {
    tasks: List<Task>;

    item task(&self: Board, index: int): alias Task = self.tasks[index];
};

// The caller binds the result with `alias`, so a reader sees that no copy happens.
val sentence = "hello world";
alias word = findFirstWord(sentence);
print(word); // Prints "hello".

// The rules:
// 1. The function returns a place inside its parameters, such as `content[0..end]` or `self.tasks[index]`,
//    or text in static memory. It cannot return a local. It can return an alias that another such call
//    returned for its parameters.
// 2. The caller does not know where the alias points. It counts as an alias with an unknown path below
//    each argument whose type can contain the result. The unknown part counts as crossing a heap buffer.
//    So while the alias is in use, each write to those arguments or their parts is an error. Reads are fine.
//    In `board.task(3)`, only `board` counts, because an `int` cannot contain a `Task`.
// 3. When several parameters could hold the result, `from` names the source:
//        item pickX(first: Point, second: Point): alias int from first = first.x;
//    `from` can also name an alias field of a parameter. Section 14 shows why.
// 4. From a read parameter, the alias is read-only. From an `&` parameter, it can write,
//    and the argument must be a var. A `text` is always read-only.
// 5. The arguments must live longer than the alias. With a temporary argument, the alias can only be
//    used in the same statement.
// 6. A returned alias can only be bound with `alias`, passed as an argument, or copied.
//    `val word = findFirstWord(sentence)` binds no owner, so it is an alias in disguise and an error.
// 7. In the function, the returned alias counts as a live alias while each `defer` runs.
//
// The function returns a pointer, or a pointer and a length for a range.
// This is Hylo's subscripts in the form of a function. Here a returned alias can only show a place that already exists.
// The syntax `: alias T` and `from` is a draft. It reads heavy, and a lighter form is welcome.

// To keep the result, copy it.
val owned_word = try copy(findFirstWord(sentence), pool);


// # 14. Alias structures

// `alias` comes in three shapes:
// - an alias for one place: `alias task = project.tasks[0];`
// - a range, an alias for a run of neighboring places: `alias station = row[0..7];`
// - an alias structure: a group of aliases and plain values.
// All three follow the same rules. The alias rule protects each place that they point into,
// and they live only as aliases, so they never outlive those places.

// An alias structure marks its alias fields with `alias`. Its other fields are plain values.
item Cursor = alias structure {
    alias content: text;
    position: int;

    // Returns the text up to the next `separator`, and moves behind it.
    // `from self.content`: the result points into what `self.content` points into, not into the cursor.
    item readUntil(&self: Cursor, separator: byte): alias text from self.content = {
        val start = self.position;
        while self.position < self.content.length and self.content.getByteAt(self.position) != separator : self.position += 1 {}
        val end = self.position;
        self.position += 1;

        return self.content[start..end];
    };
};

val reading = "Hamburg;12.0";
alias reading_cursor = Cursor { content = reading, position = 0 };
alias name = reading_cursor.readUntil(59);        // 59 is ';'.
alias temperature = reading_cursor.readUntil(10); // 10 is a newline. The text ends before one.
print(name);        // Prints "Hamburg".
print(temperature); // Prints "12.0".
// The second call changes `reading_cursor` while `name` is in use. That is legal because of `from self.content`:
// `name` points into `reading`, not into the cursor.

// The rules:
// 1. An alias structure is bound only with `alias`. A literal creates it, and each alias field gets a place.
// 2. Its fields are aliases of any shape, or plain values. A field that owns heap memory is an error,
//    because an alias owns nothing and frees nothing. So an `alias structure` is never `owning`.
// 3. An alias field cannot point elsewhere after creation. `reading_cursor.content = other` is an error.
//    Plain fields can change.
// 4. An alias field can write only if its place can.
// 5. It cannot be a field of a normal structure or an element of a list.
//    It can be a field of another alias structure.
// 6. It leaves a function only as a returned alias. Each alias field must then point into the parameters.
// 7. The alias rule protects each place that its alias fields point into.
//    Passing `&reading_cursor` counts as passing `&` for each place that a writable alias field points into.

// Decision: with alias structures, `alias` is part of the type system, but only as one yes-or-no property.
// The model has two layers with the same rules:
// 1. Alias mode: any value can be held as an alias, as in `alias task = tasks[0]`. Its type stays normal.
// 2. Alias types: `int[]`, `text`, and each `alias structure` can only be held in alias mode.
// An alias type has no parameter. Rust writes the borrow into the type, as in `Iter<'a, T>`.
// Here the compiler tracks where an alias points at the place where it is created.
// The only annotation like a lifetime is `from` in a signature, and it never appears inside a type.
// Precedent: Swift's non-escapable types (`~Escapable`), such as `Span`. See open point 20.12 for generics.


// # 15. Generators

// A generator is a function that gives a `for` loop one element at a time.
// Its return type starts with `yield`. Each `yield` pauses the function and gives the loop one element.
item words(content: text): yield alias text = {
    var start = 0;
    var index = 0;
    while index <= content.length : index += 1 {
        if index == content.length or content.getByteAt(index) == 32 {
            yield content[start..index];
            start = index + 1;
        }
    }
};

for each_word in words(sentence) {
    print(each_word); // Prints "hello", then "world".
}

// A generator can also yield plain values.
item countTo(limit: int): yield int = {
    var number = 1;
    while number <= limit : number += 1 {
        yield number;
    }
};

// A generator can loop over another generator. So a filter is a generator with a `for`, an `if`, and a `yield`.
item longWords(content: text, minimum: int): yield alias text = {
    for each_word in words(content) {
        if each_word.length >= minimum {
            yield each_word;
        }
    }
};

// The rules:
// 1. A generator can only be the subject of a `for` loop. It is not a value:
//    it cannot be bound, stored, or returned.
// 2. Its paused state is like an alias structure that the compiler builds.
//    So its locals can hold aliases into its parameters.
// 3. A yielded alias follows the rules for returned aliases in section 13.
//    While the loop runs, the arguments are locked.
// 4. The loop binding ends at the end of each step. It cannot be kept for the next step.
// 5. `break`, `return`, and the end of the loop end the generator. Each `defer` in the generator runs then.
// 6. The compiler keeps the paused state in the frame of the loop. A generator never allocates.
//
// Precedent: generators in Python and C#, and Swift's `_read` and `_modify` accessors, which `yield` a place.
// A generator covers most iterators. A cursor that is kept between separate calls needs an alias structure.


// # 16. Closures

// A closure is a small function written inline, as in `docs/feature-designs/closures/proposal.md`:
// `(parameters) => expression`, or `(parameters) => { ... }`. A function type is `(text) => boolean`.
// A closure takes the values that it uses along. Each value gets in one of four ways:

item Rules = owning structure { blocked: List<String>; item allows(self: Rules, user: text): boolean = ...; };

// a) A plain value is copied.
val minimum = 3;
val isLong = (user: text) => user.length >= minimum;

// b) An owner is moved in with `^` in the capture list. The closure owns it now, and the name is dead outside.
val salutation = try String("Hello, ", pool);
val greetUser = [^salutation] (user: text) => { print(salutation); print(user); };
greetUser("Ada");

// c) A value that the closure only reads, and that is not plain, is held as an alias. No marker is needed.
var rules = Rules { blocked = [] };
val isAllowed = (user: text) => rules.allows(user);

// d) A var that the closure changes is held with `&` in the capture list.
var total = 0;
points.forEach([&total] (point) => { total += point.x; });

// These four ways decide the kind of the closure, with the same three kinds as everything else:
// - only copies: a plain closure. It can be stored, returned, and sent to another thread.
// - at least one moved owner: an owning closure. It is destroyed like any owner, and destroys what it owns.
// - at least one alias or `&` capture: an alias closure. The alias rules apply.

// An alias closure can be passed into calls, such as `forEach`, `filter`, or `sort`.
// It can never be stored in a normal structure. It can be returned only as `: alias ...`,
// and only if it points into the parameters, never into the locals:
item checkWith(rules: Rules): alias (text) => boolean = (user) => rules.allows(user); // OK: points into a parameter
//     item makeLocal(): alias (text) => boolean = {
//         val local_minimum = 3;
//         return (user) => user.length >= local_minimum; // error: `local_minimum` is a local
//     };
// So a closure that points into a stack frame can never outlive it.

// A function type says what it can hold:
// - `(text) => boolean`: a plain closure. A structure that holds one can stay a plain `structure`.
// - `owning (text) => boolean`: may hold moved owners. A structure that holds one must be `owning`.
// - There is no function type for an alias closure in a field, so that case cannot be written.
item Validator = structure { check: (text) => boolean; };
val validator = Validator { check = (user) => user.length >= minimum }; // OK: holds a copy of `minimum`
// val broken = Validator { check = isAllowed }; // error: `isAllowed` holds `rules` as an alias

// A read parameter of a function type accepts every kind, because a read parameter cannot store anything.
//     item forEach(self: List<T>, action: (T) => unit): unit = ...;
// Passing a closure with `&total` counts as passing `&total` for the overlap rule.

// The capture list `[^x, &y]` is placeholder syntax. See open point 20.13.


// # 17. Errors

// Errors follow `docs/feature-designs/error-handling/proposal.md`:
// - A function that can fail declares its error set after `!`: `User ! UserServiceError`.
// - `try x` passes an error to the caller. It is a `return`, so each `defer` and `errdefer` runs.
// - `x catch (error) { ... }` handles the error as one value.
// - `x catch { .Case(data) => ..., ... }` handles each case. The compiler checks that each case is covered.
// - A call that can fail without `try` or `catch` is a compile error.

// An error set is plain unless it says `owning`, the same as structures.
item ReadError = error {
    NotFound,
    PermissionDenied,
    OutOfMemory,
};

item JsonError = error {
    UnexpectedCharacter: structure { character: byte; position: int; },
    UnterminatedString: structure { position: int; },
    OutOfMemory,
};

// An `owning error` may carry owners. It is destroyed like any owner when the handler is done with it.
item UserServiceError = owning error {
    MissingEmail: structure { userUuid: String; },
    OutOfMemory,
};
//     val user = createUser(payload, pool) catch (error) {
//         respond(400, error.asJsonApiError(), pool);
//         return;
//     };
// If building the data of an error fails, the function returns its plain `OutOfMemory` case instead.
// So each error set that allocates has an `OutOfMemory` case.

// An error set wraps the errors of the calls inside it. `try ... as .Case` puts the inner error into a case:
item ConfigError = error {
    Read: ReadError,
    Json: JsonError,
    MissingField: structure { position: int; },
};
//     item loadConfig(path: text, system: System): Config ! ConfigError = {
//         val content = try readFile(path, system) as .Read;
//         val json = try parseJson(content, system.allocator) as .Json;
//         ...
//     };
// A private helper may also merge sets: `Config ! ReadError || JsonError`.
// Error sets in signatures are never inferred, so a signature always says what can fail.
// `OutOfMemory` alone is a built-in error set with one case. A `try` passes it into each error set
// that has an `OutOfMemory` case, without `as`. Otherwise each allocation would need `as .OutOfMemory`.

// `errdefer` runs only when the scope is left with an error. It cleans up a resource that a function
// would hand over on success:
//     item openLog(path: text, system: System): Log ! LogError = {
//         var file = try system.io.openFile(path);
//         errdefer file.close(system.io);            // runs only on an error exit
//         val header = try file.readLine(system.io); // on error: `file` is closed, then the error returns
//
//         return Log { file = file, header = header }; // success: `file` moves into the `Log`, no `errdefer` runs
//     };
// Memory needs no `errdefer`: an owner that has not moved is destroyed on each exit anyway.
// `defer` counts on all exits, and `errdefer` counts only on error exits. The compiler checks each exit
// separately, including the hidden one inside each `try`. Forgetting the `errdefer` is a compile error.
// Moving a resource ends its pending `errdefer`. The compiler knows at each exit whether it has moved,
// so this needs no flag at run time.
// A `^` parameter is an owner in the callee. If the callee fails, the parameter is destroyed there.
// So `try values.append(^value, allocator)` leaks nothing when `append` runs out of memory.
// Zig has the same keyword.


// # 18. Owning pointers

// A list has a pointer inside, but it is not a reference.
// A reference is a second path to data that something else owns.
// An owning pointer is the only path to its data, and it is the owner.
// The precise rule is: nothing stores a pointer to data that something else owns.

// A type that contains itself needs an owning pointer for the inner value.
// A list works today. `Heap<T>` holds exactly one value on the heap.
// `Heap(^value, allocator)` allocates one cell. `Heap<T>` moves, and it is destroyed like any owner.
// The optional type `T?` and `none` are planned and not designed.
//     item Node = owning structure {
//         value: int;
//         left: Heap<Node>?;
//         right: Heap<Node>?;
//     };
item Folder = owning structure {
    name: String;
    children: List<Folder>;
};


// # 19. Input, output, and the system

// `Io` is a handle, like `Allocator`. A function that does input or output takes an `Io`.
// There is no global function for input or output: no printing, no files, no network, no clock,
// no command-line arguments, and no environment variables without a handle.
// So a function without an `Io` cannot do any input or output, and its signature shows that.
// Precedent: Zig passes an `Io` interface the same way it passes an `Allocator` (planned for Zig 0.16).
// The experimental language Zero passes a `World` to `main`. Austral calls such values capabilities.

// `main` gets its handles from the runtime, bundled in a plain structure.
item System = structure {
    allocator: Allocator;
    io: Io;
};

// Handles copy freely, so `System` is a plain type and a normal read parameter.
// `main` can return an error. The runtime then prints the case and exits with status 1.
//     item main(system: System): unit ! MainError = {
//         alias arguments = system.io.arguments(); // the runtime owns them, so there is nothing to free
//         system.io.output().write("started");
//     };

// A smaller handle gives only part of the access. A function that only writes takes an `Output`,
// so its signature shows that it cannot read files or open connections.
//     item log(out: Output, message: text): unit = { out.write(message); };
//     log(system.io.output(), "started");

// A file is a resource: an `opaque owning structure` that only `close` can consume.
//     item File = opaque owning structure {
//         descriptor: int;
//
//         item close(^self: File, io: Io): unit = {
//             val .{ descriptor } = self;   // allowed: inside the module of `File`
//             io.closeDescriptor(descriptor);
//         };
//     };
//     var file = try system.io.openFile("app.log");
//     defer file.close(system.io);
//     val count = try file.readInto(&buffer, system.io);  // fills the free capacity of a String, never grows it

// `Io` also decides how waiting works. The same code runs with each implementation:
// - blocking calls on one thread, as fast as C,
// - a pool of operating system threads,
// - an event loop, such as `io_uring` on Linux, with tasks compiled into state machines like the
//   generators in section 15. Stacks never move, so `&` and aliases stay valid.
// Tests can pass an `Io` that fakes files and the network.

// Tasks and futures:
// `io.async` takes a closure, starts it, and returns a future. `await` gives the result.
//     item readBoth(system: System): String ! ReadError = {
//         var first = system.io.async(() => readFile("a.txt", system));
//         errdefer first.cancel(system.io);    // `cancel` waits, asks the task to stop, and frees any result
//         var second = system.io.async(() => readFile("b.txt", system));
//         errdefer second.cancel(system.io);   // without this, an error from `first` would leave `second` live
//         val first_text = try first.await(system.io);
//         val second_text = try second.await(system.io);
//
//         var both = try copy(first_text, system.allocator);
//         try both.append(second_text, system.allocator);
//         return both;
//     };

// The rules:
// 1. A future is linear, like a resource. It must be consumed exactly once, by `await` or `cancel`.
//    Forgetting a future is a compile error. On each path, including each error exit, each future must
//    be awaited or cancelled. `cancel` waits like `await` and asks the task to stop.
// 2. A future holds its closure. If the closure is an alias closure, the future is an alias too,
//    so it must be awaited in the scope of the places that it points into. This gives structured concurrency.
// 3. The overlap rule holds across live futures: a place that one live future can write
//    cannot be used by another call or future until the first one is awaited.
//    With rules 2 and 3, two tasks never write the same place, and no task writes a place that another reads.
// 4. Values moved into the closure with `^` belong to the task. They are safe on another thread.
// 5. `io.async` means "may run out of order". With a blocking `Io`, it runs the closure at once.
//    `io.concurrent` means "must run at the same time", for example a producer and a consumer that wait
//    on each other. It fails when the `Io` cannot run two tasks at once.
//    Using `io.async` where `io.concurrent` is needed can deadlock. The compiler cannot see this in general.

// The cost: `System` must be passed through each layer, as allocators must.
// One structure for all handles keeps that to one parameter.


// # 20. Open points

// Each point has an example of the problem and the options. Syntax in the options is a placeholder.

// ## 20.1 Explicit or automatic frees (decided)

// Decided on 2026-12-20: memory is freed explicitly for now. Each owner must be consumed on each path,
// by a move, `free(^x)`, or `close`. Resources stay explicit, as before (section 7).
// This reverses the decision of 2026-12-16. Automatic frees can still come later, because that change only
// relaxes rules: each program with explicit frees stays valid, and `free(^x)` stays as an early free.
// The other direction would break each program, so explicit frees are the safer start.
// Facts behind the decision:
// 1. The prototype in `experiments/reference-checker` found both options sound (slices 1 to 10).
// 2. `explicit-vs-automatic-frees.md` compares three programs: explicit frees cost 6% more lines,
//    and 3% if `free` frees memory recursively. With an arena, the cost is 3 to 4%.
// 3. The open cost is `errdefer` in functions that allocate more than once. The prototype does not test early exits
//    yet, so that is the next thing to check.
// History: on 2026-12-16, memory was freed automatically. The paper ports showed that each `try` is an exit,
// and each exit had to account for each owner with `defer` and `errdefer`.

// ## 20.2 Arenas (decided)

// In Zig, an arena is freed at once: one arena for each request, with no single frees.
//     arena scratch {
//         val lines = try split(content, "\n", scratch);
//         total += lines.length;
//     } // Frees all of `scratch` at once.
// Two problems:
// 1. Single frees. Solved: a value from the arena is a reference, not an owner, so it needs no free.
// 2. A value from the arena must not move to a place that lives longer than the arena.
//    Solved: the reference points into the arena, so the arena cannot be freed while the reference is in use.
// Decided on 2026-12-20: option C, written `-> new arena.*`. `learning-matcha-systems-draft2.mt` shows it.
// Slice 10 of the prototype in `experiments/reference-checker` found it sound: a million programs, no hole.
// A value in an arena is a reference to a new place in the arena, so it needs no free, and it cannot outlive the arena.
// Option A: no arenas. Allocators live forever, and pools reuse freed memory. This was the choice until 2026-12-20.
// Option B: arenas with a runtime check. The arena counts its live values, and its end panics if the count is not 0.
// Option C: region typing. A function that returns a value from a given allocator says so, like `from` for
//     returned aliases. That is close to lifetimes, but it would keep arenas and compile-time safety.

// ## 20.3 Out of memory

// Each call that allocates can fail, so this file writes `try` before each of them, as Zig does.
// The ports show how often that is.
// Option A: keep it. Each allocation shows that it can fail.
// Option B: allocation panics when memory runs out, as in Rust, and methods such as `tryAppend` return the error.

// ## 20.4 Panics

// A panic skips each `defer` and each automatic destroy.
// Option A: a panic stops the process. The operating system takes back the memory. This file assumes this.
// Option B: a panic unwinds the stack and runs each `defer`. Necessary if a program can recover from a panic.

// ## 20.5 The unsafe layer

// Allocators need raw memory and raw pointers. C interop needs them too.
// Something like an `unsafe` block or an `unsafe` module is needed. The safe model is built on top.
// The safety promise then means "safe outside unsafe code", as in Rust.

// ## 20.6 Moving one part out of a value

//     val station_name = current.name;   // What is in `current.name` after this line?
//     val first_task = project.tasks[0]; // What is in `project.tasks[0]`?
// Option A: forbid it. Use destructuring, `alias`, `copy`, or `replace`. Suggested.
// Option B: allow a move out of a field. The value is partly dead until the field gets a new value.

// ## 20.7 Threads and shared state

// Moving a value into a task is safe: the value has one owner, and an alias cannot leave its scope.
// Independent tasks already work. `todo-server.draft.mt` starts one task for each connection: each task owns
// its connection, and the data lives in a database behind a handle. It needs a task group, like Trio's nursery
// or Zig's `Io.Group`, that starts tasks, frees each finished one, and is awaited exactly once.
// Still open: things that several tasks share and change, such as a cache, metrics counters, or a rate limiter.
// Option A: library types behind plain handles, like `Database`. The library makes concurrent use safe inside
//     the unsafe layer, and the program never sees the sharing. Suggested.
// Option B: tasks get only moved values and copies, and talk through queues.
// Option C: a lock type in the library that owns a value and gives out one `&` access at a time.
// `docs/feature-designs/concurrency/proposal.md` was written for the old model with a garbage collector.

// ## 20.8 `copy`, `replace`, and `swap` for each type

// These work for each type, so they are generic functions.
// Option A: compiler intrinsics in `standard/memory`, until generics exist.
// Option B: each type writes its own functions.

// ## 20.9 Functions over fixed arrays of any length

// `item sum(numbers: int[3])` takes only length 3. A range parameter `int[]` covers most cases.
// Generics over the length, `int[N]`, can come later.

// ## 20.10 Top-level owners and vars (decided)

// A function can write a top-level var without an `&` at the call.
// Then neither the alias rule nor the overlap rule sees the write. This breaks memory safety.
//     var all_points: List<Point> = []; // top level
//     item grow(): unit ! OutOfMemory = { try all_points.append(.{ x = 0, y = 0 }, heap); };
//     for point in all_points {
//         try grow();  // can move the buffer
//         point.x = 1; // writes to freed memory
//     }
// A top-level `val` lives until the program ends, because nothing frees it early. So functions can read it safely.
// A top-level `var` stays dangerous, even if a function only reads it:
//     item addCopies(&target: List<Point>, allocator: Allocator): unit ! OutOfMemory = {
//         for point in all_points { try target.append(point, allocator); } // only reads `all_points`
//     };
//     try addCopies(&all_points, heap);  // one argument, no overlap: the buffer moves under `point`
// Option A: functions can read top-level `val`s, but cannot name top-level `var`s at all.
// Option B: top-level code is the body of `main`, and its names are locals.
// Option C: a function declares which top-level vars it uses. A call counts as a use of each of them.
// Option D: a runtime check, as Swift does for global variables.
// Decided on 2026-12-16: option A.

// ## 20.11 Indexes that differ for sure

// The compiler treats each index as possibly equal to each other index. That is safe but sometimes too strict:
//     alias cell = grid[0][0];
//     try grid[1].append(5, pool); // error, but `grid[1]` can never be `grid[0]`
// Option A: accept it.
// Option B: two different constant indexes count as different places. Suggested.

// ## 20.12 Generics and alias types

// A generic type or function must know whether its type parameter may be an alias type.
//     List<text>           // a list of aliases: fine as a local, never as a field or a returned value
//     item first<T>(items: T[]): T = ...;
// Option A: type parameters never accept alias types. Simple, but `List<text>` in section 7 would be an error.
// Option B: a type parameter accepts alias types only when it says so, as Swift writes `T: ~Escapable`.
//     A `List<text>` is then itself an alias value: a local that locks what its elements point into.
// Generics come after this model, so this point can wait. `docs/feature-designs/generics/proposal.md` exists.

// ## 20.13 Capture syntax for closures

// `[^salutation] (user: text) => ...` and `[&total] (point) => ...` are placeholders, as in C++.
// Plain copies and aliases need no marker, so most closures have no capture list.

// ## 20.14 The cost of the `Io` interface

// Each operation calls through the `Io` interface, which is an indirect call.
// When a program uses only one implementation, the compiler can call it directly.
// Option A: guarantee that, as Zig plans to.
// Option B: make `Io` and `Allocator` compile-time parameters. That needs generics.

// ## 20.15 Alias unions

// A union whose case holds an alias, such as a query parameter that points into the caller's text:
//     item SqlParameter = alias union { Text: text, Int: int };
//     try db.query(io, "SELECT ... WHERE title = $1", [.Text(title)], allocator);
// It would follow the rules of alias structures (section 14). The server port needs it.

// Findings of the design review from 2026-12-15:
//
// A review of this draft and its ports found the core sound on a single thread: the alias rule, the overlap
// rule, returned aliases with `from`, the linear rule with `defer` and `errdefer`, and the allocator rules.
// It found three design flaws where the linear rule meets other features (20.16 to 20.18), some smaller
// gaps (20.19 and 20.20), and three problems that only matter for concurrency (20.21 to 20.23).

// ## 20.16 Destroying values: opaque types, resources, and containers (design flaw)

// Written before 20.1 was decided. Since then, there is no `free`: read "destroy" where this point says `free`.
// `free` takes a value apart, and only an opaque type's own module may take it apart. Together with the
// linear rule, that causes three problems:
// 1. A list of resources can never be freed, even after each file is closed. The compiler only sees the type.
//        var files: List<File> = [];
//        while files.length > 0 { files.pop().close(io); }
//        free(^files);   // error: `free` would have to take apart a `File`
// 2. A failing call cannot give a resource back. If `files.append(^file, pool)` runs out of memory,
//    `append` must consume `file`, but it is not in the module of `File` and has no `Io`.
// 3. It spreads to plain memory. A library type with private fields that only holds memory, such as a hash map,
//    blocks `free` for each structure and list that contains it.
// The cause: `opaque` now means two things, "my fields are private" and "nobody but me can destroy me".
// The automatic-frees ports have the same gap: they let the compiler free `QueryResult`, a library type.
//
// Option A: destructors. Each value is destroyed when its scope ends, as in C++, Rust, and Swift.
//     The compiler generates the destructor for types that only hold memory. A type such as `File` writes its own:
//         destructor (^self: File) = { self.io.closeDescriptor(self.descriptor); };
//     A destructor cannot fail. A type also offers an explicit `close` that reports errors, for code that cares.
//     `free`, `overwrite`, and most `defer` and `errdefer` lines go away. This decides 20.1 and goes further:
//     the closing of resources becomes automatic too. The cost is a hidden call at the end of each scope.
// Option B: memory is destroyed automatically, resources stay linear. A type that only holds memory gets a
//     generated or written destructor that only frees memory. A resource must still be consumed explicitly,
//     on each path, and lists of resources too. Two tools make that possible:
//         for ^file in ^files { file.close(io); }   // a consuming loop: moves each element out, consumes the list
//         try files.reserve(1, allocator);          // may fail, but nothing has moved yet
//         files.appendWithinCapacity(^file);        // cannot fail, so `file` is never stuck
//     Each close that runs is written in the code, and forgetting one is a compile error.
//     A wrapper such as `opaque structure FileList { files: List<File>; ... }` with a `closeAll` method is then
//     a pattern for reuse, not a requirement.
// Option C: like B, but each resource also has a destructor, used only where explicit code is impossible:
//     when a list of resources is destroyed, or when a failing call drops a resource that it received.
// Option D: collections of resources are wrapped, and the wrapper is trusted.
//     1. A single resource is checked fully: a `File` in a variable must be closed on each path.
//     2. A collection of resources must live inside an opaque type with its own consuming method.
//        The wrapper is a resource itself, so the compiler checks that its method is called.
//     3. Inside the module of that type, the compiler trusts the programmer. `forget(^x)` drops a value
//        without consuming it, and it is allowed only there. It marks where the programmer takes responsibility.
//            item FileList = opaque owning structure {
//                files: List<File>;
//
//                item closeAll(^self: FileList, io: Io): unit = {
//                    val .{ files } = self;
//                    while files.length > 0 {
//                        files.pop().close(io);
//                    }
//                    forget(^files); // "I took care of this"
//                };
//            };
//     4. A `List<File>` may only exist inside such a module, as a field or a local.
//     A missed file is a leak, not a memory error, so memory safety holds. Rust allows forgetting a value too.
//     It needs no destructors, no consuming loop, and no hidden calls. Trust sits in the wrappers only.
//     A failing `append` is handled inside the module: with `reserve` first, or as the author decides.
//
// Current choice: option D for resources. Opaque types that only hold memory, such as a hash map, are a separate
// case: they get a destroy method that `free` calls when it reaches them. The compiler generates it from the fields,
// or the type writes its own. Then lists and structures that contain them can be freed again.
// The consuming loop from option B is dropped: an early exit from its body would leave elements behind.

// ## 20.17 Function types and the kinds of closures (design flaw, solution noted)

// A function type such as `(text) => boolean` does not say what the closure holds or what a call does.
// 1. No closure that can only be called once. The server's closure moves its connection out when it runs:
//        [^connection] () => serveConnection(^connection, ...)
//    A second call would move `connection` twice. Rust has `FnOnce` for this.
// 2. An alias closure can escape. Section 16 says a read parameter of a function type accepts each kind,
//    "because a read parameter cannot store anything". That is not true: a function can store a plain parameter.
//        item keep(check: (text) => boolean): Validator = .{ check = check };
//        val validator = keep((user) => rules.allows(user)); // holds `rules` as an alias, and now escapes
// 3. A call that writes is invisible in the callee. A closure with `[&log]` passed as `action: () => unit`
//    can be run by two tasks at the same time. The caller sees one argument, so the overlap rule does not help.
// 4. A stored or returned closure has no fixed size. `Validator { check = ... }` puts captured values into a field.
// Current solution:
// 1. A function type carries the mode of a call, with the markers of the parameter forms:
//    - `(text) => boolean`: a call only reads. It can be called any number of times, also by two tasks at once.
//    - `&() => unit`: a call writes, as with `[&total]`. Calling it counts as passing `&` to the closure.
//    - `^() => unit`: a call consumes the closure, as with `[^connection]`. It can be called exactly once.
//          item runTwice(action: &() => unit): unit = { action(); action(); };
//          item runOnce(action: ^() => unit): unit = { action(); };
//    Rust has the same three: `Fn`, `FnMut`, and `FnOnce`.
// 2. Two tasks that call the same writing closure overlap, because each call counts as `&action`. Point 3 above is solved.
// 3. A read parameter of a function type is an alias in the callee: it can be called and passed on,
//    but not stored or copied. Storing needs `^`, and an alias closure cannot be passed to `^`:
//          item keep(check: (text) => boolean): Validator = .{ check = check };  // error: `check` is an alias here
//          item keep(^check: (text) => boolean): Validator = .{ check = check }; // OK
// 4. A field of a function type holds a function without captures, which is a pointer, or a closure boxed on the
//    heap with an explicit allocator:
//          val validator = Validator { check = try Closure((user) => user.length >= minimum, pool) };
//    Parameters need no box, because a closure passed to a call stays in the frame of the caller.
//    Generics could later avoid the box for stored closures, as Rust does.
// Section 16 still shows the older rules. It changes when this solution is final.

// ## 20.18 Two properties instead of three kinds (design flaw, solution noted)

// Section 16 calls plain, owning, and alias "the same three kinds as everything else", and section 14 says
// an alias structure is never owning. But some values are both:
// - a future over an alias closure: it must be awaited, and it cannot escape (19.1 and 19.2);
// - a closure with one `^` capture and one alias capture;
// - a `List<text>` (20.12, option B): it owns a buffer, and it holds aliases;
// - the paused state of a generator that owns locals.
// Current solution:
// 1. Two separate properties of a type, and all four combinations exist:
//    - "must be consumed": the type owns something (`owning`, `String`, `List`, `File`, futures);
//    - "contains an alias": the type has alias fields or alias captures, so its values cannot escape.
//    Each value that cannot escape has the same reason: it holds an alias somewhere inside.
// 2. The `alias` keyword keeps its first meaning: a second name for a place that already exists.
//        alias task = project.tasks[0];          // a place
//        alias name = row[0..7];                 // a range
//        alias word = findFirstWord(sentence);   // a returned alias
// 3. A new value is bound with `val` or `var`, even if it contains an alias:
//        var cursor = Cursor { content = row, position = 0 };
//        var task = system.io.async(() => rules.allows("ada"));
//    The compiler checks both properties from the type. A reader sees them in the declaration:
//    `alias structure` means "a structure with alias fields", and `owning` means "must be consumed".
//    Both can stand together: `alias owning structure`. Rust works alike: `let` everywhere, and whether a value
//    holds a borrow comes from its type.
// 4. Closures, futures, and containers get both properties from their parts. A closure with `^` captures
//    must be consumed, and one with alias captures cannot escape. A `List<T>` cannot escape if `T` cannot.
// Changes when this is final: section 14 drops "bound only with `alias`" and "never owning",
// and section 16 describes closures with the two properties instead of three kinds.
// Concern: for a reader, the line between "a name for a place" (`alias`) and "a new value that contains an alias"
// (`val` with an alias type) can feel thin. The simple test: does the right side name a place that already
// exists? Then `alias`. Does it create something new? Then `val` or `var`.

// ## 20.19 Temporary owners in expressions that can fail (decided)

//     try project.tasks.append(.{ name = try String("Build", pool), dependencies = try List.of([0], pool), ... }, pool);
// If the second `try` fails, the first `String` is a temporary without a name, so no `errdefer` can free it.
// The same happens with a temporary owner passed to a call that fails before it consumes it.
// Solved for memory by automatic frees (20.1): the compiler destroys the temporaries of an expression that
// leaves with an error.
// Decided on 2026-12-16 for resources: a resource must get a name before anything else in the same expression
// can fail. The compiler rejects the expression otherwise:
//     val log = Log { file = try system.io.openFile(path), header = try readHeader(path, system) }; // error
// Written with a name, so that an `errdefer` can close it:
//     var file = try system.io.openFile(path);
//     errdefer file.close(system.io);
//     val header = try readHeader(path, system);
//     val log = Log { file = file, header = header };

// ## 20.20 Two missing local rules

// 1. A generator that yields a writable alias must count as passing `&` to the loop body.
//    Otherwise the generator can keep an alias below the place that it yields, and the body can move it.
// 2. Two writable alias fields of one alias structure that point into the same place must count as
//    overlapping when the structure is passed with `&`.

// ## 20.21 Futures and the minimal alias rule (concurrency, postponed)

//     var check = system.io.async(() => rules.allows("ada"));  // the task reads `rules` through an alias
//     try rules.blocked.append(try String("bob", pool), pool);  // the parent writes while the task reads
// Rule 3 of section 19 only protects places that a future can write. The minimal alias rule allows the write,
// because overwriting in place is safe when nothing else runs. A task that runs or waits at the same time
// breaks that assumption. A direct assignment in the parent, such as `shape = .Square(1)`, is not covered either.
// Direction: while a future is live, everything that it holds as an alias is frozen for everyone, and
//     everything that it holds with `&` cannot be used at all. Generators already lock their arguments this way.

// ## 20.22 Where the state of a task lives (concurrency, postponed)

// Section 19 says tasks are state machines like generators, and `io.async` takes no allocator.
// But a generator is not a value, and a future is: it can be moved, while the task holds pointers into its own state.
// One of these must give: `Io` allocates the state without showing it, a future can never move, or each task
// gets its own stack. Recursive code that waits has no fixed state size at all. `TaskGroup.spawn` in the server
// already takes an allocator, so the two APIs disagree.

// ## 20.23 Allocators used by several tasks (concurrency, postponed)

// Handles are plain and can go to any task, and each value stores the handle of its allocator.
// So each allocator must be safe for use by several tasks at once, including a pool such as `request_pool`.


// Unchanged from `proposal.md`: equality by contents, no zero values, and opaque constructors.
