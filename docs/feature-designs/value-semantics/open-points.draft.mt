// Open points of the systems design of Matcha.
// Moved on 2026-12-21, word for word, from section 20 of `learning-matcha-systems.draft.mt`.
// That draft now lives in mario-brain (01-projects/02-software/01-matcha/value-semantics-history/).
// Some points refer to its sections. The current design is `learning-matcha-systems-draft2.mt`.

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
