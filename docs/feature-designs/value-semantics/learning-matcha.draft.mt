// DRAFT from 2026-12-11. This file does not compile. It is a tour of a memory model that is not implemented.
//
// It follows the style of `matcha-compiler/examples/learning-matcha.mt`.
// It changes `proposal.md` in this folder in five places:
// 1. `var` becomes `slot`.
// 2. `alias` is new.
// 3. Identity structures are gone. Nothing replaces them.
// 4. Values that own heap memory move on assignment. A copy is an explicit call.
// 5. There is no garbage collector.
// 6. A `moved` parameter keeps its argument.
//
// The model in one paragraph:
// Everything is a value, and each value has exactly one owner. A name is a value (`val`), a place
// that can change (`slot`), or a second name for a place (`alias`). A function changes the value of
// its caller only through an `&` parameter. Nothing can store a reference to a value that something
// else owns. The compiler frees memory when the owner's scope ends.
//
// Sections:
// 1. Where values live
// 2. `val` and `slot`
// 3. Assignment: one rule
// 4. Copies
// 5. Parameters
// 6. `&` and `moved` parameters
// 7. `alias`
// 8. `for` and `match` bindings
// 9. Ranges
// 10. Returning values
// 11. Owning pointers
// 12. Caches, services, and other single things
// 13. Freeing memory
// 14. Shared state without shared references
// 15. Open points, each with an example

item { printInt, printString } = import "builtin";
item { copy } = import "standard/memory";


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
// `names` is a small header (pointer and length) in the stack frame. It owns one heap buffer.
val names: string[] = ["Ada", "Grace"];

// You read the memory layout from the type:
// - `int`, `boolean`, `Point`, `Line`: no heap memory.
// - `string`, `T[]`: exactly one heap buffer, owned by the value.
// - A structure with a `string` or `T[]` field: the header is inline, the buffer is on the heap.


// # 2. `val` and `slot`

// `val` names a value. The value and all its parts never change.
val origin = Point { x = 0, y = 0 };
// origin.x = 1; // error: `origin` is a val, so its parts are frozen too

// `slot` names a place. You can replace its value and change each part of it.
slot cursor = Point { x = 0, y = 0 };
cursor.x = 3;
cursor = Point { x = 7, y = 7 };

// The compiler warns about a `slot` that never changes.
// So each `slot` that you read in a program changes somewhere.


// # 3. Assignment: one rule

// An assignment copies the direct bytes of the value.
// If the value owns heap memory, the old name is dead.
//
// The rule has two results, and the type decides which one you get.

// Plain types own no heap memory: `int`, `boolean`, and structures with only plain fields.
// The direct bytes are the whole value. Both names stay usable.
val first_point = Point { x = 1, y = 2 };
slot second_point = first_point;
second_point.x = 10;
printInt(first_point.x); // Prints 1.

// Strings, arrays, and structures that contain them own heap memory.
// The direct bytes are the header. The buffer is not copied.
// Two headers for one buffer would mean two owners, so the old name dies. This is a move.
val first_names: string[] = ["Ada", "Grace"];
val second_names = first_names;
// printInt(first_names.length); // error: `first_names` was moved to `second_names`

// A move is an error only when you use the old name later.
// An assignment never allocates.


// # 4. Copies

// A copy of a value that owns heap memory is an explicit call.
// `copy` comes from `standard/memory`, so the import shows that this file can allocate through it.
val original: int[] = [1, 2, 3];
slot changed = copy(original);
changed.append(4);
printInt(original.length); // Prints 3.

// Spread builds a new value from an existing one. It is construction, so it is visible too.
val more = [..original, 4];


// # 5. Parameters

// A parameter is a read-only value. Passing an argument does not copy it and does not move it.
// The caller keeps its value. The compiler can pass a pointer, and the program cannot tell.
item sumNumbers(numbers: int[]): int = {
    slot sum = 0;
    for number in numbers {
        sum += number;
    }

    return sum;
};

val measurements: int[] = [2, 3, 4];
printInt(sumNumbers(measurements));
printInt(measurements.length); // `measurements` is still usable.

// A function cannot store a plain parameter, because the caller still owns the value.
// Section 6 has the two other parameter forms.


// # 6. `&` and `moved` parameters

// A function that changes the value of its caller marks the parameter with `&`.
// The caller passes `&x`, and `x` must be a slot. The same marker is in both places.
item stretch(&line: Line): unit = {
    line.to.x += 1;
};

slot path = Line { from = .{ x = 0, y = 0 }, to = .{ x = 5, y = 5 } };
stretch(&path);
// stretch(&line); // error: `line` is a val, and `&` needs a slot

// A method that changes its receiver takes `&self`. The call `x.method()` passes `&x` for you.
item Counter = structure {
    count: int;

    item increment(&self: Counter): unit = {
        self.count += 1;
    };

    item isEmpty(self: Counter): boolean = self.count == 0;
};

slot visits = Counter { count = 0 };
visits.increment();

// The reference ends when the call returns. It cannot be stored and it cannot be returned.

// In one call, a place passed with `&` must not overlap another argument.
item addInto(&target: int[], source: int[]): unit = {
    for number in source {
        target.append(number);
    }
};

slot totals: int[] = [1, 2];
// addInto(&totals, totals);     // error: `totals` is passed with `&` and as a second argument
addInto(&totals, copy(totals));  // OK

// Two different fields cannot overlap, so this form is legal: `f(&path.from, &path.to)`.
// The compiler cannot prove that two indexes differ, so `swap(&totals[0], &totals[1])` is an error.
// The array has a method for that case.
totals.swap(0, 1);

// A function that keeps its argument marks the parameter with `moved`.
// The argument moves into the function, and the caller's name is dead after the call.
item Registry = structure {
    users: string[];

    item register(&self: Registry, moved user: string): unit = {
        self.users.append(user);
    };
};

slot registry = Registry { users = [] };
val admin_name = "Ada";
registry.register(admin_name);
// printString(admin_name); // error: `admin_name` was moved into `register`
registry.register("Grace");  // A temporary moves too.

// There is no marker at the call. A move is never marked: `val second = first` has none either.
// The compiler rejects each later use of the dead name, so a move cannot mislead a reader.
// `&x` is different. Later code reads a changed value, so the call must show it.

// The three parameter forms:
// - `user: string` reads.
// - `&user: string` changes the caller's value.
// - `moved user: string` keeps the value.
//
// Without `moved`, a function can store only a copy: `self.users.append(copy(user))`.
// `append` keeps its argument: `item append(&self: T[], moved element: T)`.
// Hylo has the same mode and names it `sink`.


// # 7. `alias`

// An alias is a second name for a place. No copy happens.
// A write through the alias is a write to the place.
item Task = structure {
    name: string;
    done: boolean;
};

item Project = structure {
    tasks: Task[];
};

slot project = Project { tasks = [.{ name = "Design", done = false }] };

alias task = project.tasks[0];
task.done = true;
task.name = "Design review";
// `project.tasks[0]` has both changes.

// The lock rule: while an alias is in use, writes to its place go only through the alias.
alias tasks = project.tasks;
// project.tasks.append(.{ name = "Build", done = false }); // error: `project.tasks` is locked by `tasks`
tasks.append(.{ name = "Build", done = false });            // OK
// The lock ends after the last use of the alias.

// An alias of an alias is a longer path to a part of the same place.
alias all_tasks = project.tasks;
alias first_task = all_tasks[0];
first_task.done = false;
// While `first_task` is in use, `all_tasks` and `project` are locked.

// An alias is local. It cannot be a structure field and it cannot be returned.
// An alias of a slot can write. An alias of a val is read-only.


// # 8. `for` and `match` bindings

// A `for` or `match` binding is an alias for the element or the payload. It is not a copy.
// It can write when the subject is a slot.
slot points: Point[] = [.{ x = 1, y = 1 }, .{ x = 2, y = 2 }];
for point in points {
    point.x *= 10; // Changes the element in `points`.
    // points.append(point); // error: `points` is locked by the loop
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

slot shape: Shape = .Rectangle(.{ width = 3, height = 4 });
match shape {
    .Rectangle(size) => {
        size.width *= 2; // Changes the payload of `shape`.
        // shape = .Empty; // error: `shape` is locked by the arm
    },
    .Square(side) => {},
    .Empty => {},
};

// The lock is the reason why this is memory safe without a garbage collector.
// No write can move the array buffer or change the union case while a binding points into it.


// # 9. Ranges

// A range of a string or an array is a place. So `alias` and `&` work on it, with the same lock rule.
// No bytes are copied.
item hashBytes(text: string): int = {
    slot hash = 0;
    slot index = 0;
    while index < text.length : index += 1 {
        hash = (hash * 31 + text.getByteAt(index)) % 1000003;
    }

    return hash;
};

val row = "Hamburg;12.0";
alias station = row[0..7];
printString(station);              // Prints "Hamburg".
printInt(hashBytes(row[8..12]));   // A range as an argument.

// A range cannot be a structure field and a function cannot return one.
// To keep a position, store the indexes.
item Span = structure {
    start: int;
    end: int;
};


// # 10. Returning values

// A function can create a value and return it. The return moves the value to the caller.
// The heap buffer stays where it is. Only the header moves.
item createGreetings(): string[] = {
    slot greetings: string[] = [];
    greetings.append("hello");
    greetings.append("moin");

    return greetings;
};

val greetings = createGreetings(); // This binding is now the owner.

// A function cannot return a reference to one of its locals.
// It returns the value, not the address, so that error cannot be written.


// # 11. Owning pointers

// An array value has a pointer inside, but it is not a reference.
// A reference is a second path to data that something else owns.
// An owning pointer is the only path to its data, and it is the owner.
//
// The precise rule is: nothing stores a pointer to data that something else owns.
// Arrays and strings are owning pointers, so they are legal in fields.
item Station = structure {
    name: string;        // Owns its bytes.
    temperatures: int[]; // Owns its buffer.
};

// A type that contains itself needs an owning pointer for the inner value.
// An array works today. `Heap<T>` holds exactly one value on the heap. It needs generics.
// `Heap<T>` is not a shared object. It has one owner, it moves on assignment, and `copy` makes a second heap value.
// It comes from `standard/memory`. `Heap(value)` allocates one cell, and its parameter is a `moved` parameter.
// Access is transparent: `root.left.value` shows no pointer, the same as `points[0].x`.
// The optional type `T?` and `none` are planned and not designed.
//     item Node = structure {
//         value: int;
//         left: Heap<Node>?;
//         right: Heap<Node>?;
//     };
//     val leaf = Node { value = 1, left = none, right = none };
//     val root = Node { value = 2, left = Heap(leaf), right = none }; // `leaf` is dead after this line.
item Folder = structure {
    name: string;
    children: Folder[];
};

// The bytes of a string are reachable through the string: `text.getByteAt(index)` and `text.length`.
// The raw address of the bytes is not a value in the language.


// # 12. Caches, services, and other single things

// A cache or a service is a normal structure. It needs no special kind of type.
item PriceCache = structure {
    currency: string;
    hits: int;

    item create(moved currency: string): PriceCache = .{ currency = currency, hits = 0 };

    item record(&self: PriceCache): unit = {
        self.hits += 1;
    };
};

// `PriceCache` has a string field, so it moves. A silent second copy cannot exist.
slot cache = PriceCache.create("EUR");
val moved_cache = cache;                // `cache` is dead after this line.
val second_cache = copy(moved_cache);   // A second cache is a visible call.

// The old proposal had identity structures for this case, with several holders of one object.
// A second holder needs a garbage collector, reference counts, or a borrow checker.
// Here each value has one holder at each moment, so it needs none of them.
// One gap is left: a structure with only plain fields that stands for a resource. See open point 15.6.


// # 13. Freeing memory

// The compiler inserts the free. There is no garbage collector and no manual free.
item printReport(): unit = {
    val header = "Report";             // Owns a heap buffer.
    val lines: string[] = ["a", "b"];  // Owns a buffer, and each element owns its bytes.
    printString(header);
    // Scope end. The compiler frees `lines` and its elements, then `header`.
};

// A moved value is not freed by its old name. The new owner frees it.
// A value that a function returns is freed by the caller.
// An `alias` and an `&` parameter own nothing, so they free nothing.
// An assignment to a slot frees the old value of the slot first.


// # 14. Shared state without shared references

// One value owns the state. A function that needs a part of it takes that part as a parameter.
item CartService = structure {
    open_carts: int;

    item openCart(&self: CartService, prices: PriceCache): unit = {
        self.open_carts += 1;
    };
};

item App = structure {
    prices: PriceCache;
    carts: CartService;
};

slot app = App {
    prices = PriceCache.create("EUR"),
    carts = .{ open_carts = 0 },
};

// `app.carts` and `app.prices` are different fields, so the overlap rule accepts this call.
app.carts.openCart(app.prices);

// The signature of `openCart` shows what it changes (`&self`) and what it only reads (`prices`).
// A framework can pass the fields of `App` to a handler by parameter type.
// That needs generics, compile-time reflection, and function values.


// # 15. Open points

// Each point has an example of the problem and the options. No option is decided.
// Syntax in the options is a placeholder.

// ## 15.1 A function that returns a range

// A range is legal as an alias and as an argument. A function cannot return one today.
item findFirstWord(text: string): string = {
    slot end = 0;
    while end < text.length and text.getByteAt(end) != 32 : end += 1 {}

    return text[0..end]; // A range into the caller's `text`.
};

// Option A: forbid it. The function returns a copy, which allocates.
//     return copy(text[0..end]);
// Option B: return the indexes. The caller makes the range.
//     item findFirstWordSpan(text: string): Span = ...;
//     val span = findFirstWordSpan(row);
//     alias word = row[span.start..span.end];
// Option C: allow it with a rule: the result borrows from the argument.
//     alias word = findFirstWord(row);  // `row` is locked while `word` is in use
// Option C needs a check at each call. With two parameters, the signature must say which one the result borrows from.

// ## 15.2 Concurrency

// Nothing in the model says what two threads can share.
slot request_count = 0;
// spawn({ request_count += 1; });
// spawn({ request_count += 1; });  // Two writers for one slot.

// Option A: a thread gets only moved values and copies. Threads talk through queues.
// Option B: a lock type in the library that owns a value and gives out one `&` access at a time.
//     Several threads must hold the lock itself, and that needs a counted type.
// Option C: one thread, as in JavaScript, with asynchronous functions.

// ## 15.3 Closures

// A closure that uses a slot of its surroundings keeps a reference to that slot.
slot clicks = 0;
// val countClick = () => { clicks += 1; };
// If `countClick` is stored or returned, it can live longer than `clicks`.

// Option A: a closure captures by move or by copy only. It cannot change a slot of its surroundings.
// Option B: a closure that captures a slot is local, like an alias. It cannot be stored or returned.
// Option C: both. The capture form decides.

// ## 15.4 Mutable strings

// With one owner, a change in place is safe. Today strings are immutable.
slot title = "hello";
// title.setByteAt(0, 72); // "Hello"

// Option A: strings stay immutable. A byte array `byte[]` is the mutable form, with a conversion in both directions.
// Option B: a `slot` string can change in place, the same as an array.
// Both options need a byte type first, which is part of the sized integers.

// ## 15.5 `copy` for each type

// `copy` must work for each type that can be copied. That is a generic function.
val station_copy = copy(Station { name = "Hamburg", temperatures = [120, 85] });

// Its signature would be `item copy<T>(value: T): T`, and Matcha has no generics yet.
// Option A: a compiler intrinsic that is exported from `standard/memory`, until generics and compile-time reflection exist.
// Option B: no intrinsic. Each type writes its own function.
//     item copyStation(station: Station): Station = .{
//         name = copyString(station.name),
//         temperatures = copyInts(station.temperatures),
//     };

// ## 15.6 Resources and cleanup

// This structure has only plain fields, so by the rule in section 3 it is a plain type.
item File = structure {
    descriptor: int;
};

// val log = openFile("app.log");
// val same_log = log;   // A plain copy. Both names stay usable.
// Two names now stand for one open file. Who closes it, and how often?

// Option A: a cleanup function that the compiler calls when the owner's scope ends.
//     item File = structure {
//         descriptor: int;
//         cleanup(&self: File) { closeDescriptor(self.descriptor); };
//     };
//     The rule from section 3 gets one more clause:
//     a structure is plain if all its fields are plain and it has no cleanup function.
//     Then `File` moves, and `copy` refuses it.
// Option B: no cleanup functions. The programmer calls `log.close()`, and a second close is a runtime error.
// Option A puts user code into the inserted free. That is a hidden call at scope end.

// ## 15.7 Reads through the original name while an alias can write

alias active_task = project.tasks[0];
active_task.done = true;
printInt(project.tasks.length); // A read through the original name.
active_task.name = "Review";

// Option A: allow the read. Only writes through the original name are locked. `proposal.md` has this rule for loops.
// Option B: forbid the read too. The original name is unusable while the alias is in use. Hylo does this.
// Option B is simpler to check and to explain. Option A accepts more programs.

// ## 15.8 Early exits

// The compiler must insert the free on each path out of a scope.
item readFirstLine(path: string): string = {
    val content = readFile(path);   // Owns a heap buffer.
    if content.length == 0 {
        return "";                  // `content` must be freed here.
    }
    val lines = content.split("\n");

    return copy(lines[0]);          // `lines` and `content` must be freed here.
};

// A `return` has a clear answer: free each live owner, then return.
// A panic has two options.
// Option A: a panic stops the process. Nothing is freed, and no cleanup function runs.
// Option B: a panic unwinds the stack and runs each free and each cleanup function.
// Option A is simple. Option B is necessary if a program can recover from a panic.

// ## 15.9 Moving a part out of a value

// A field or an element that owns heap memory cannot be copied by an assignment.
slot current = Station { name = "Hamburg", temperatures = [120, 85] };
// val station_name = current.name;    // Moves the string out. What is `current.name` after this line?
// val first_task_moved = project.tasks[0]; // Moves an element out. What is `project.tasks[0]`?

// Option A: forbid both. Use `alias`, `copy`, or a function that puts a new value in and gives the old one back.
//     val station_name = replace(&current.name, "");
// Option B: allow a move out of a field. `current` is then partly dead until the field gets a new value.
//     A move out of an array element stays forbidden, because the compiler cannot track indexes.
// Rust uses option B for fields and option A for elements.


// Unchanged from `proposal.md`: opaque structures, equality by contents, no zero values, and spread.
