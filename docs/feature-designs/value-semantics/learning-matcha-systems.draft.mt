// DRAFT from 2026-12-13. This file does not compile. It is a tour of a memory model that is not implemented.
//
// It follows the style of `matcha-compiler/examples/learning-matcha.mt`.
// It builds on `learning-matcha.draft.mt` in this folder and changes it in ten places:
// 1. `slot` is `var` again.
// 2. `moved` parameters become `^` parameters. The call shows `^x` too.
// 3. The alias rule is only as strict as memory safety needs. Several aliases into one value can write.
// 4. A function can return an alias into its parameters. The return type says `alias`.
// 5. Arrays with a fixed size, such as `int[3]`.
// 6. Explicit allocators. Each call that allocates takes an `Allocator`.
// 7. Explicit frees. Each value that owns heap memory must be moved exactly once:
//    to a new owner, to a `return`, or to `free`.
// 8. Alias structures: a group of aliases and plain values.
// 9. Generators: functions that give a `for` loop one element at a time.
// 10. Input and output only through an `Io` handle, which `main` gets in a `System`.
//
// The goal is a systems language with explicit allocators and memory safety.
// It needs no garbage collector, no reference counts, no lifetime annotations, and no borrow checker.
//
// The model in one paragraph:
// Everything is a value, and each value has exactly one owner. Memory forms a forest: each owner is the
// root of a tree, and each heap buffer has exactly one pointer to it. A name is a value (`val`), a place
// that can change (`var`), or a second name for a place (`alias`). An alias never outlives the places
// it names. Each allocation names its allocator, and each free is visible in the code. The compiler
// checks that each owner is freed exactly once, and that no write frees memory that an alias still shows.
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
// 11. Returning values and aliases
// 12. Alias structures
// 13. Generators
// 14. Arrays with a fixed size
// 15. Owning pointers
// 16. Input, output, and the system
// 17. Open points, each with an example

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
// Giving memory back to the operating system is not possible. See open point 17.4.

// The state of an allocator lives in a global table, never inside a value.
// Zig's `FixedBufferAllocator` over a stack array is not possible: it would be a stored reference
// to memory that something else owns, and it would dangle when that value is freed or moved.
// So a structure that holds an `Allocator` holds only the handle. Freeing the structure does not free the allocator.

// Each call that allocates takes the allocator as a parameter. A reader sees where memory comes from.
val greeting = concat("Hello, ", "Ada", pool);

// The value stores the handle of the allocator that made its current buffer.
// `free` uses the stored handle, so it takes no allocator and can never use the wrong one.

// A method that can grow takes the allocator as its last argument. A method that cannot grow takes none.
var names: string[] = [];           // Empty: no buffer yet, so no allocator is needed.
defer free(^names);                 // Section 5 explains `free` and `defer`.
names.append(^greeting, pool);      // Can grow: takes the allocator.
names.insert(0, copy("Grace", pool), pool);
names.reserve(100, pool);           // Makes room for 100 more elements at once.
names.swap(0, 1);                   // Cannot grow: no allocator.
val last = names.pop();             // Cannot grow: no allocator. `last` is a new owner.
defer free(^last);

// Growth uses the allocator that the call gives. It makes the new buffer there, frees the old buffer
// through the stored handle, and stores the new handle. So switching allocators is safe:
//     list.append(^first, pool_a);   // The buffer comes from `pool_a`.
//     list.append(^second, pool_b);  // Room left: no growth, and `pool_b` is not used.
//     list.append(^third, pool_b);   // Growth: the new buffer comes from `pool_b`. The old one is freed through `pool_a`.
//     free(^list);                   // Frees through `pool_b`.
// The array moves to the new allocator at its next growth. Each buffer is freed through the allocator that made it.
// Zig's `ArrayList` takes the allocator in each call too, but stores none. There a switch is undefined behavior.

// To put a whole value into another allocator at once, copy it there.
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
// Then each call that can grow must be able to fail too (open point 17.1),
// and an operator cannot allocate, because it cannot return an error (open point 17.2).

// Allocators themselves need raw memory. They are written in an unsafe layer. See open point 17.8.


// # 5. Freeing memory

// Each value of an owning type must be moved exactly once before its scope ends:
// - to a new owner: `val other = names;` or `registry.register(^name, heap);`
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
// A panic stops the process. See open point 17.7.

// Where branches join, each owner must be in the same state on every path: alive on all, or moved on all.
//     if is_admin {
//         registry.register(^name, heap);
//     } else {
//         free(^name);   // Without this line: error, `name` is moved in one branch only.
//     }
// Rust allows the mixed case and frees through a hidden flag at the end of the scope.
// Here each path shows what happens to the value. Austral has the same rule.
// An owner with a pending `defer free` cannot be moved anywhere else.
// A move inside a loop body is an error, unless the body gives the name a new value before the next step.

// Destructuring takes an owner apart in one step. The old name is dead, and each named field is a new owner.
//     item Station = structure {
//         name: string;
//         temperatures: int[];
//         count: int;
//     };
//     val .{ name, temperatures, .. } = station; // `station` is dead after this line.
//     free(^name);
//     free(^temperatures);
// `..` may only skip plain fields. A skipped owning field would never be freed,
// so the compiler requires each owning field to be named.
// Destructuring works only on an owner: a `val`, a `var`, or a `^` parameter. Never on an alias,
// an `&` parameter, or a read parameter. Austral takes linear records apart the same way.
// A single field cannot be moved out on its own. See open point 17.12.


// # 6. Copies

// A copy of an owning value is an explicit call, and it names the allocator.
// The copy is deep: the header, the buffer, and each buffer that the elements own.
// The cost grows with the size of the value. That is the price of one owner for each value.
val original: int[] = [1, 2, 3] in heap;
defer free(^original);
var changed = copy(original, heap);
defer free(^changed);
changed.append(4, heap);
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
// A method that keeps its receiver takes `^self`. The call `x.method()` moves `x` without a marker,
// the same way `&self` needs none. The compiler rejects each later use of `x`.
//     item close(^self: LineReader, system: System): unit = ...;
//     reader.close(system); // `reader` is dead after this line.

// A function that keeps its argument marks the parameter with `^`.
// The caller passes `^x`, and `x` is dead after the call. The same marker is in both places.
item Registry = structure {
    users: string[];

    item register(&self: Registry, ^user: string, allocator: Allocator): unit = {
        self.users.append(^user, allocator);
    };
};

var registry = Registry { users = [] };
defer free(^registry);
val admin_name = copy("Ada", heap);
registry.register(^admin_name, heap);
// printString(admin_name); // error: `admin_name` was moved into `register`
registry.register(copy("Grace", heap), heap); // A temporary has no name, so it needs no marker.

// A plain call borrows, so a move at a call is the exception. That is why it has a marker.
// An assignment always moves, so it needs none.

// The three parameter forms:
// - `user: string` reads.
// - `&user: string` changes the caller's value.
// - `^user: string` keeps the value.
// Mojo uses `x^` for the same idea. Hylo names the mode `sink`.

// In one call, a place passed with `&` must not overlap any other argument.
// The callee trusts that its read parameters do not change during the call.
// The check sees through aliases. An alias counts as its place, and a returned alias from
// section 11 counts as each argument that it could point into:
//     alias first_task = board.task(0);
//     merge(&first_task, board); // error: `first_task` is inside `board`
item addInto(&target: int[], source: int[], allocator: Allocator): unit = {
    for number in source {
        target.append(number, allocator);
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
        .{ name = "Design", done = false, dependencies = [] },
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
// second.dependencies.append(3, heap);
// error: if both indexes are equal, `append` can move the buffer that holds `first_dependency`
// free(^project); // error: moves out a place that contains live aliases

// An alias can only change what it shows through a write in the same function.
// It cannot be a field of a normal structure and it cannot be stored. It can be passed as an argument,
// and it leaves a function only as a returned alias (section 11), which locks the arguments.
// So each change that an alias shows is visible in the same function or marked with `&` at a call.
// An alias of a var can write. An alias of a val is read-only.
// Each alias ends after its last use.

// An alias owns nothing, so it can never become an owner.
// `free(^task.name)` and `registry.register(^task.name, heap)` are errors: they would free bytes that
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

// A range cannot be a field of a normal structure. To keep a position there, store the indexes.
// An alias structure (section 12) can hold a range.
item Span = structure {
    start: int;
    end: int;
};


// # 11. Returning values and aliases

// A function can create a value and return it. The return moves the value to the caller.
// Only the header moves. The caller owns the value and must free it.
item createGreetings(allocator: Allocator): string[] = {
    var greetings: string[] = [];
    greetings.append(copy("hello", allocator), allocator);
    greetings.append(copy("moin", allocator), allocator);

    return greetings;
};

val greetings = createGreetings(heap);
defer free(^greetings);

// A function can also return an alias into its parameters. The return type starts with `alias`.
item findFirstWord(text: string): alias string = {
    var end = 0;
    while end < text.length and text.getByteAt(end) != 32 : end += 1 {}

    return text[0..end];
};

// From an `&` parameter, the returned alias can write.
item Board = structure {
    tasks: Task[];

    item task(&self: Board, index: int): alias Task = self.tasks[index];
};

// The caller binds the result with `alias`, so a reader sees that no copy happens.
val sentence = "hello world";
alias word = findFirstWord(sentence);
printString(word); // Prints "hello".

// The rules:
// 1. The function returns a place inside its parameters, such as `text[0..end]` or `self.tasks[index]`.
//    It cannot return a local. It can return an alias that another such call returned for its parameters.
// 2. The caller does not know where the alias points. It counts as an alias with an unknown path below
//    each argument whose type can contain the result. The unknown part counts as crossing a heap buffer.
//    So while the alias is in use, each write to those arguments or their parts is an error. Reads are fine.
//    In `board.task(3)`, only `board` counts, because an `int` cannot contain a `Task`.
// 3. When several parameters could hold the result, `from` names the source:
//        item pickX(first: Point, second: Point): alias int from first = first.x;
//    `from` can also name an alias field of a parameter. Section 12 shows why.
// 4. From a read parameter, the alias is read-only. From an `&` parameter, it can write,
//    and the argument must be a var.
// 5. The arguments must live longer than the alias. With a temporary argument, the alias can only be
//    used in the same statement: `printString(findFirstWord(readLine(heap)))` is OK, but
//    `alias w = findFirstWord(readLine(heap))` is an error.
// 6. A returned alias can only be bound with `alias`, passed as an argument, or copied.
//    `val word = findFirstWord(sentence)` is an error: `word` would own bytes that `sentence` owns.
// 7. In the function, the returned alias counts as a live alias while each `defer` runs.
//    Otherwise a `defer` could move memory after the alias was made:
//        item firstTask(&self: Project): alias Task = {
//            defer self.tasks.append(...); // error: the returned alias sits in this buffer
//            return self.tasks[0];
//        };
//
// The function returns a pointer, or a pointer and a length for a range.
// This is Hylo's subscripts in the form of a function. Hylo needs coroutines (`yield`), because a
// subscript can compute a temporary value. Here a returned alias can only show a place that already exists.
// The syntax `: alias T` and `from` is a draft. It reads heavy, and a lighter form is welcome.

// To keep the result, copy it.
val owned_word = copy(findFirstWord(sentence), heap);
defer free(^owned_word);


// # 12. Alias structures

// `alias` comes in three shapes:
// - an alias for one place: `alias task = project.tasks[0];`
// - a range, an alias for a run of neighboring places: `alias station = row[0..7];`
// - an alias structure: a group of aliases and plain values.
// All three follow the same rules. The alias rule protects each place that they point into,
// and they live only as aliases, so they never outlive those places.

// An alias structure marks its alias fields with `alias`. Its other fields are plain values.
item Cursor = alias structure {
    alias text: string;
    position: int;

    // Returns the bytes up to the next `separator`, and moves behind it.
    // `from self.text`: the result points into what `self.text` points into, not into the cursor.
    item readUntil(&self: Cursor, separator: int): alias string from self.text = {
        val start = self.position;
        while self.position < self.text.length and self.text.getByteAt(self.position) != separator : self.position += 1 {}
        val end = self.position;
        self.position += 1;

        return self.text[start..end];
    };
};

val reading = "Hamburg;12.0";
alias cursor = Cursor { text = reading, position = 0 };
alias station_name = cursor.readUntil(59); // 59 is ';'.
alias temperature = cursor.readUntil(10);  // 10 is a newline. The text ends before one.
printString(station_name); // Prints "Hamburg".
printString(temperature);  // Prints "12.0".
// The second call changes `cursor` while `station_name` is in use. That is legal because of `from self.text`:
// `station_name` points into `reading`, not into `cursor`.

// The rules:
// 1. An alias structure is bound only with `alias`. A literal creates it, and each alias field gets a place.
// 2. Its fields are aliases of any shape, or plain values. A field that owns heap memory is an error,
//    because an alias owns nothing and frees nothing.
// 3. An alias field cannot point elsewhere after creation. `cursor.text = other` is an error.
//    Plain fields can change.
// 4. An alias field can write only if its place can. Here `text` is read-only, because `reading` is a val.
// 5. It cannot be a field of a normal structure or an element of an array.
//    It can be a field of another alias structure.
// 6. It leaves a function only as a returned alias. Each alias field must then point into the parameters.
// 7. The alias rule protects each place that its alias fields point into.
//    The overlap rule sees through it: passing `&cursor` counts as passing `&` for each place
//    that a writable alias field points into.

// Decision: with alias structures, `alias` is part of the type system, but only as one yes-or-no property.
// The model now has two layers with the same rules:
// 1. Alias mode: any value can be held as an alias, as in `alias task = tasks[0]`. Its type stays normal.
// 2. Alias types: an `alias structure` can only be held in alias mode. That is a property of the type.
// An alias type has no parameter. Rust writes the borrow into the type, as in `Iter<'a, T>`, so each use
// carries it. Here the compiler tracks where an alias structure points at the place where it is created,
// the same as for a plain alias. The only annotation like a lifetime is `from` in a signature,
// and it never appears inside a type.
// Precedent: Swift's non-escapable types (`~Escapable`), such as `Span`. Their values cannot leave their scope,
// and a function that returns one says which argument it depends on.
// The cost shows up with generics. See open point 17.21.


// # 13. Generators

// A generator is a function that gives a `for` loop one element at a time.
// Its return type starts with `yield`. Each `yield` pauses the function and gives the loop one element.
item words(text: string): yield alias string = {
    var start = 0;
    var index = 0;
    while index <= text.length : index += 1 {
        if index == text.length or text.getByteAt(index) == 32 {
            yield text[start..index];
            start = index + 1;
        }
    }
};

for word in words(sentence) {
    printString(word); // Prints "hello", then "world".
}

// A generator can also yield plain values.
item countTo(limit: int): yield int = {
    var number = 1;
    while number <= limit : number += 1 {
        yield number;
    }
};

// A generator can loop over another generator. So a filter is a generator with a `for`, an `if`, and a `yield`.
item longWords(text: string, minimum: int): yield alias string = {
    for word in words(text) {
        if word.length >= minimum {
            yield word;
        }
    }
};

// The rules:
// 1. A generator can only be the subject of a `for` loop. It is not a value:
//    it cannot be bound, stored, or returned.
// 2. Its paused state is like an alias structure that the compiler builds.
//    So its locals can hold aliases into its parameters.
// 3. A yielded alias follows the rules for returned aliases in section 11.
//    While the loop runs, the arguments are locked.
// 4. The loop binding ends at the end of each step. It cannot be kept for the next step.
// 5. `break`, `return`, and the end of the loop end the generator. Each `defer` in the generator runs then.
// 6. The compiler keeps the paused state in the frame of the loop. A generator never allocates.
//
// Precedent: generators in Python and C#, and Swift's `_read` and `_modify` accessors, which `yield` a place.
// A generator covers most iterators. A cursor that is kept between separate calls needs an alias structure.
// A general `Iterator` interface needs generics.


// # 14. Arrays with a fixed size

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

// A fixed array can be passed where a read parameter has type `int[]`.
// The function sees it as a range. An `&` parameter of type `int[]` does not accept it,
// because the function could change its length.
printInt(sumNumbers(primes));

// A fixed array maps to a C array, so C interop can use it directly.


// # 15. Owning pointers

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


// # 16. Input, output, and the system

// `Io` is a handle, like `Allocator`. A function that does input or output takes an `Io`.
// There is no global function for input or output: no printing, no files, no network, no clock,
// no command-line arguments, and no environment variables without a handle.
// So a function without an `Io` cannot do any input or output, and its signature shows that.
// Earlier sections call `printString` and `printInt` without a handle, to keep the examples short.
//
// Precedent: Zig passes an `Io` interface the same way it passes an `Allocator` (planned for Zig 0.16).
// The experimental language Zero passes a `World` to `main`. Austral calls such values capabilities.

// `main` gets its handles from the runtime, bundled in a plain structure.
item System = structure {
    allocator: Allocator;
    io: Io;
};

// Handles copy freely, so `System` is a plain type and a normal read parameter.
//     item main(system: System): unit = {
//         val text = readFile("app.log", system);
//         defer free(^text);
//         system.io.output().write(text);
//     };

// A smaller handle gives only part of the access. A function that only writes takes an `Output`,
// so its signature shows that it cannot read files or open connections.
//     item log(out: Output, message: string): unit = {
//         out.write(message);
//     };
//     log(system.io.output(), "started");

// `Io` also decides how waiting works. The same code runs with each implementation:
// - blocking calls on one thread, as fast as C,
// - a pool of operating system threads,
// - an event loop, such as `io_uring` on Linux, with tasks compiled into state machines like the
//   generators in section 13. Stacks never move, so `&` and aliases stay valid.
// Tests can pass an `Io` that fakes files and the network.

// Tasks and futures:

// `io.async` starts a call that may run out of order, and returns a future.
// `io.await` takes the future and gives the result. The syntax is a placeholder. It needs function values.
//     item readBoth(system: System): string = {
//         val first = system.io.async(readFile, "a.txt", system);
//         val second = system.io.async(readFile, "b.txt", system);
//         val first_text = system.io.await(^first);
//         defer free(^first_text);
//         val second_text = system.io.await(^second);
//         defer free(^second_text);
//
//         return concat(first_text, second_text, system.allocator);
//     };

// The rules:
// 1. A future is linear, like an owner. It must be moved exactly once, into `await` or `cancel`.
//    Forgetting a future is a compile error, the same as forgetting a `free`.
//    The rule for branches from section 5 covers early exits: on each path, each future must be awaited or cancelled.
//    `cancel` waits like `await` and asks the task to stop. It gives the result back, if there is one.
// 2. While a future is live, it counts as an alias into each argument that was not moved with `^`.
//    The caller cannot write a read argument, and it cannot use an `&` argument at all.
//    So a future cannot leave the scope of these places. This gives structured concurrency.
// 3. The overlap rule holds across live futures: a place passed with `&` to one live future
//    cannot be passed to another call or future until the first one is awaited.
//    With rules 2 and 3, two tasks never write the same place, and no task writes a place that another reads.
// 4. Values moved with `^` belong to the task. They are safe on another thread.
// 5. `io.async` means "may run out of order". With a blocking `Io`, it runs the call at once.
//    `io.concurrent` means "must run at the same time", for example a producer and a consumer that wait
//    on each other. It fails when the `Io` cannot run two tasks at once.
//    Using `io.async` where `io.concurrent` is needed can deadlock. The compiler cannot see this in general.

// The cost: `System` must be passed through each layer, as allocators must.
// One structure for all handles keeps that to one parameter.


// # 17. Open points

// Each point has an example of the problem and the options. Syntax in the options is a placeholder.

// ## 17.1 Growth allocates without showing it (decided)

// Decided: each method that can grow takes the allocator as its last argument (section 4).
// The handle stays stored in the header, so `free` takes none. Growth uses the allocator that the call gives,
// so switching allocators is safe, with no runtime check. An empty array `[]` needs no allocator.
// A structure that only grows its fields no longer needs to store an allocator.

// ## 17.2 Operators and literals that allocate

// `a + b` for strings, `[1, 2, 3]`, and `.{ ..user }` all allocate, and none of them has a place for an allocator.
// Option A: no allocating operators. Write `concat(a, b, allocator)` and `copy(...)`.
// Option B: a suffix for the allocator, as this file uses: `[1, 2, 3] in pool`.
// String literals: they live in static memory. Must a `val` that holds a literal be freed?
//     Option A: yes, and the free does nothing. Option B: the compiler knows the static handle and needs no free.
// The repeat literal from section 14 is needed for growable arrays too, with a count known at run time:
//     slots = [.Empty; slot_count] in allocator;

// ## 17.3 Overwriting a value that owns heap memory

// With explicit frees, each of these drops the old value without a move:
//     task.name = copy("Review", heap); // drops the old name
//     project.tasks[1] = newTask;       // drops the old task
//     shape = .Empty;                   // drops the old payload, if it owns heap memory
// Option A: forbid it. Use a function that puts a new value in and gives the old one back:
//     free(replace(&task.name, copy("Review", heap)));
// Option B: an assignment frees the old value first. That is a small, local exception to explicit frees.
// This point decides whether the model feels good or tiring. In the 1BRC port it came up once,
// for the read buffer of the line reader, so option A was not tiring there.

// ## 17.4 Arenas and explicit frees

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
// Option C: values from an arena act like aliases. They need no free, because the arena frees them.
//     They cannot leave the scope of the arena, and a function that returns one marks its allocator
//     parameter, as `: alias T` marks a returned alias. The same rule would allow an
//     allocator over a stack array. This is region typing, which is close to lifetimes.
// Option A is the current choice. Option C is the only form that keeps both arenas and compile-time safety.

// ## 17.5 Resources with only plain fields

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
// The 1BRC port needs this: `system.io.openFile(path)` returns a `File`, and `reader.close(system)` must close it exactly once.

// ## 17.6 Plain or owning depends on the fields

// Add a `string` field to `Point`, and `Point` becomes an owning type.
// Then each `val b = a; use(a)` is an error, and each `Point` needs a free.
// The compiler catches each case, but a small change breaks distant code.
// Option A: accept it.
// Option B: a type declares that it is plain, and a field that owns heap memory is then an error at the declaration.

// ## 17.7 Panics

// A panic skips each `defer` and each `free`.
// Option A: a panic stops the process. The operating system takes back the memory.
// Option B: a panic unwinds the stack and runs each `defer`. Necessary if a program can recover from a panic.
// Option A is suggested.

// ## 17.8 The unsafe layer

// Allocators need raw memory and raw pointers. C interop needs them too.
// Something like an `unsafe` block or an `unsafe` module is needed. The safe model is built on top.
// The safety promise then means "safe outside unsafe code", as in Rust.

// ## 17.9 Threads

// Memory safety also means no data races.
// Moving a value into a thread is already safe: the value has one owner, and an alias cannot leave its function.
// Shared state between threads is open.
// Option A: threads get only moved values and copies, and talk through queues.
// Option B: a lock type in the library that owns a value and gives out one `&` access at a time.
//     Several threads must hold the lock itself. That needs a shared type in the unsafe layer.
// Section 16 gives tasks through `Io`, with the alias rule and the overlap rule across live futures.
// That covers structured concurrency. Shared state that lives longer than one scope is still open.

// ## 17.10 Closures

// A closure that uses a var of its surroundings keeps a reference to that var.
// Option A: a closure captures by move or by copy only.
// Option B: a closure that captures a var is local, like an alias. It cannot be stored or returned.
// A closure that can write a var has the same hole as 17.14: a call does not show the write.

// ## 17.11 `copy` for each type

// `copy` must work for each type that can be copied. That is a generic function.
// `replace(&place, ^value)` and `array.swap(i, j)` have the same problem.
// Option A: a compiler intrinsic in `standard/memory`, until generics exist.
// Option B: each type writes its own copy function.

// ## 17.12 Moving a part out of a value

// Taking a whole owner apart is decided: destructuring (section 5).
//     item close(^self: LineReader, system: System): unit = {
//         val .{ file, buffer, .. } = self;
//         system.io.close(^file);
//         free(^buffer);
//     };
// Still open: moving one part out while the rest of the value stays in use.
//     val station_name = current.name;         // What is in `current.name` after this line?
//     val first_task = project.tasks[0];       // What is in `project.tasks[0]`?
// Option A: forbid it. Use destructuring, `alias`, `copy`, or `replace`.
// Option B: allow a move out of a field. The value is partly dead until the field gets a new value.
//     A move out of an array element stays forbidden, because the compiler cannot track indexes.
// Option A is suggested: destructuring covers the case that the 1BRC port needed.

// ## 17.13 Functions over fixed arrays of any length

// `item sum(numbers: int[3])` takes only length 3. Section 14 lets a fixed array be passed as a range.
// Generics over the length, `int[N]`, can come later.

// ## 17.14 Writes to top-level vars

// A function can write a top-level var without an `&` at the call.
// Then neither the alias rule nor the overlap rule sees the write. This breaks memory safety.
//     var all_points: Point[] = []; // top level
//     item grow(): unit = { all_points.append(.{ x = 0, y = 0 }, heap); };
//     for point in all_points {
//         grow();      // can move the buffer
//         point.x = 1; // writes to freed memory
//     }
// Option A: functions cannot write top-level vars. State goes through parameters.
// Option B: a function declares which top-level vars it writes. A call counts as a write to each of them.
// Option C: a runtime check, as Swift does for global variables.

// ## 17.15 Indexes that differ for sure

// The compiler treats each index as possibly equal to each other index. That is safe but sometimes too strict:
//     alias cell = grid[0][0];
//     grid[1].append(5, heap); // error, but `grid[1]` can never be `grid[0]`
// Option A: accept it.
// Option B: two different constant indexes count as different places.


// ## 17.16 Function values for tasks

// `io.async(readFile, "a.txt", system)` passes a function as a value. Matcha has no function values yet.
// Option A: function values without captures, like C function pointers. Closures come later (17.10).
// Option B: a keyword: `async readFile("a.txt", system) in system.io`.

// ## 17.17 Errors

// Allocation, input, and output can fail. Section 4 and section 16 assume error unions.
// Matcha has no design for errors yet. Linear values need one rule there: on the error path,
// each owner and each future must still be freed, awaited, or cancelled.

// ## 17.18 The cost of the `Io` interface

// Each operation calls through the `Io` interface, which is an indirect call.
// When a program uses only one implementation, the compiler can call it directly.
// Option A: guarantee that, as Zig plans to.
// Option B: make `Io` and `Allocator` compile-time parameters. That needs generics.


// ## 17.19 Text output and mutable buffers

// Strings are immutable, and `+` cannot allocate (17.2). So building text needs another way.
// The 1BRC port assumes a library type `TextBuffer` that owns a growable buffer:
//     var out = TextBuffer.empty();
//     defer free(^out);
//     out.write("Hamburg=", system.allocator); // Can grow, so it takes the allocator (17.1).
//     out.writeInt(12, system.allocator);
//     system.io.output().write(out.text()); // `text` returns an alias into the buffer.
// Reading a file into an existing buffer needs a mutable buffer too. The port allocates a new chunk for each read.
// Option A: strings stay immutable. A byte array `byte[]` and `TextBuffer` are the mutable forms.
// Option B: a `var` string can change in place, the same as an array.
// Both options need a byte type first, which is part of the sized integers.

// ## 17.20 A method that changes `self` and returns a read-only alias

// From an `&` parameter, a returned alias can write (section 11, rule 4). Sometimes that is more than needed:
//     item nextLine(&self: LineReader): alias string = ...; // moves the reader forward, returns a line
// The caller only reads the line, but the alias could write into the reader's buffer.
// Option A: accept it. The caller decides what it does with the alias.
// Option B: a read-only form of the returned alias, for example `: alias val string`.


// ## 17.21 Generics and alias types

// A generic function must know whether its type parameter may be an alias type.
// An alias type cannot be an array element and cannot be stored, so not every generic function can accept one:
//     item first<T>(items: T[]): T = ...; // `T[]` cannot hold an alias type.
//     item max<T>(a: T, b: T): T = ...;   // Could accept one, if the result is returned as an alias.
// Option A: type parameters never accept alias types. Simple, but generic code cannot work on cursors or ranges.
// Option B: a type parameter accepts alias types only when it says so, as Swift writes `T: ~Escapable`.
// Generics come after this model, so this point can wait.


// Unchanged from `learning-matcha.draft.mt`: shared state without shared references (section 14 there).
// Unchanged from `proposal.md`: opaque structures, equality by contents, no zero values, and spread.
