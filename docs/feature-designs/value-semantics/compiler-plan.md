# Plan: from the prototype to the real compiler

Date: 2026-12-20. Updated on 2026-12-23 for the path model and the notation with arrows and brackets. Updated on 2026-12-28 for a new order of the stages. Updated on 2026-12-29: there is only one compiler path, and stage 1 covers all plain values. Updated on 2026-12-31: steps 1 to 4 of stage 1 are done, and the next steps are new. Status: the hybrid restart and stage 1 are decided. The later stages are a proposal.

## Where the compiler was before the rebuild

This section describes commit `96eb1da`, which became release 0.4.0.

`matcha-compiler/` was about 26,400 lines of Zig 0.17.1. It emits textual LLVM IR and links against a small runtime.

The pipeline (`src/compiler/pipeline.zig`):
1. Lexer.
2. Parser.
3. Module loader.
4. Semantic analysis: control-flow validation, name resolution, type checking, and runtime representation.
5. Lowering into side tables.
6. LLVM emission straight from the typed AST.

How far it is from the draft:

| Draft (`learning-matcha-systems-draft2.mt`) | Old compiler |
|---|---|
| Plain structures copy on assignment | Structures are heap objects with identity. `val alias = original` aliases the same object, and `==` compares identity. |
| `*T`, `&T`, `[]T`, `.*`, arrows and brackets for places | No references. `*` is only multiplication, and arrays are written `T[]`. |
| Explicit frees, allocators, arenas | Boehm GC (`runtime/matcha_runtime.zig`, `-lgc`) |
| `Box`, `List`, closures, generics, `!`/`try` | None of them. Arrays and strings are built in. |
| A checker over a control-flow graph | No IR with basic blocks. Diagnostics have one span and stop at the first error. |

The pipeline is easy to extend. Each pass is a small struct with one entry function. NodeIds are global and side tables use them as keys. Each binding has a unique `SymbolId`, and field accesses carry a field index.

## The approach: keep the front end, rebuild from the typed AST onwards

Decided on 2026-12-20: a hybrid restart.

**Why not evolve in place.**
1. The new model needs a control flow graph for each function: for the checker, for frees, and for `defer` and `errdefer`. Before, LLVM IR came straight from the AST, so moving to these graphs rewrites the 5,000-line backend (lowering and emission) anyway.
2. The backend is built around heap structures with identity and GC calls. Each step towards value semantics would touch all of it.
3. Every intermediate state would have to keep the GC, the identity semantics and the old tests working. That is compatibility code that gets deleted later.

**Why not restart fully.** The lexer, parser, module loader, diagnostics, CLI, linker integration and test helpers fit the new language almost unchanged. That is about 8,000 to 10,000 working, tested lines.

**What stays, and is extended:**
- lexer and parser, extended with references, generics, closures, `!` and `try`
- module loader
- diagnostics, extended with a second span
- CLI, toolchain and test helpers

**What is changed in place:**
- name resolution and type checking. The rules for plain values are almost the same as today. Stage 5 (generics) is the most likely point for a larger rebuild.

**What is rebuilt:**
- a lowered program, with a control flow graph for each function
- the reference checker on the control flow graphs, which follows `path-model.md`
- LLVM IR from the control flow graphs, with explicit memory and no GC from the start

## How: one compiler that breaks for a while

Decided on 2026-12-29. Before, the new compiler was a second path next to the old one, and both had to work.

1. **One path.** The compiler on `main` may stop working while the new backend is built. Release 0.4.0 contains the complete old compiler, and it can compile the two target programs.
2. **The old backend is gone.** It was deleted at the end of the first part of stage 1, together with the garbage collector and the built-in strings. The `--next` flag existed only until then.
3. **Tests go with their feature.** When a feature is removed, its e2e tests and example programs are removed too. So a green run still means something.

## The two target programs

Two real programs show that the new compiler can replace the old one.

| Program | Today | Done when |
|---|---|---|
| JSON parser | `matcha-compiler/examples/todo-api-round-trip/json.mt` | It gives the same results as release 0.4.0 on a fixed set of inputs, also for wrong input. |
| 1BRC | `matcha-compiler/examples/one-billion-row-challenge` | It prints `expected-output.txt` for `measurements.txt`. |

1. Both programs have a paper port here: `todo-api-round-trip.draft.mt` and `one-billion-row-challenge.draft.mt`. The ports still use the older syntax with `alias`. They must move to the syntax of `learning-matcha-systems-draft2.mt` first.
2. Both need lists, strings, unions and errors. The JSON parser also needs recursive types, and 1BRC needs file input. So both can work after stage 8. Neither needs closures, contracts or an arena. `List<T>` is library code from stage 7 on.
3. Proposal: 1BRC must not get slower. The old compiler takes 102 seconds for the full input.
4. Both programs stop compiling in stage 1, because `T[]` and the built-in strings go away.

## Stages

Each stage ends with working programs and tests in the test suite. From stage 3 on, random programs are also compared with the prototype during development (see "The oracle").

1. **Plain values.** `int`, `boolean`, `unit`, structures, unions and fixed arrays, with functions, `if`, `match` and loops. Nothing needs a heap. The steps, in this order:
   1. **Front end.** Fixed arrays such as `[4]int` arrive, and `T[]` goes away. A field of a `val` or of a parameter cannot be written. A type that contains itself by value is an error, because its size is infinite.
   2. **Control flow graphs.** The types, a printer for tests, and the builder for all plain values.
   3. **LLVM IR from the control flow graphs,** with a small runtime without a GC. A union is a plain value here: its case number, and space for its largest payload.
   4. **Clean-up.** The old backend, the `--next` flag and the tests of removed features go away. Steps 1 to 4 are done.
   5. **A `main` item** instead of top-level statements. Every module contains only items. This step is done. `main` has no parameters yet. It gets its `System` parameter when references exist. Still missing: constants as items, such as `item LIMIT = 10;`, that functions can read.
   6. **An explicit `never` type.** `return`, `leave` and `continue` have this type, and it fits every other type. A function can declare it as its return type. It replaces `ExitBehaviorAnalyzer`. This step is done.
   7. **Sized integers:** `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32` and `u64`. There is no `int`. A literal without an expected type and every length is an `i64`. There are no silent conversions, and overflow stops the program. An index can have any integer type. This step is done. Still missing: conversions between the types, and operations that wrap around.
2. **References and slices.**
   - Slices of fixed arrays: `numbers[0..2]` gives a `[]T`. How an expression makes a `[&]T` is open, see D21 in `decision-record.md`. They need no heap.
   - String literals are slices of bytes, `[]u8`, in the memory of the program. They do not promise UTF-8. That is the task of `String` in the library. From here on, programs can print text again. This part is done, with `[]T` as a type, `length`, an index, `for` and `==`. A literal is the only source of a slice so far. `text[2..5]`, `text[2..]`, `text[..5]` and `text[..]` give a part of a slice without a copy. A range is only a notation in brackets, not a value. A range that does not fit stops the program. A byte literal such as `'{'` is always a `u8` and holds one ASCII character. A character that needs more bytes, such as `ü`, is an error there, because no single byte of a text can be equal to it.
   - Syntax and types for `*T`, `&T`, `*x`, `&x` and `.*`. This part is done for parameters, local variables and `self`. Structures, unions, arrays, slices, results and other references cannot hold a reference yet. So a reference only goes down into calls and never outlives the function that holds its target. The memory behind it stays valid, even without the checker. The next limits go away with stage 4.
   - `*` is a prefix in expression position and multiplication between operands, so the parser can tell them apart.
   - `moving` arrives here, because a `&T` cannot be copied. A `&T` in a local variable is moved already. The keyword for structures is missing.
   - A method that changes `self` works again, with `self: &Point`. From stage 1 on, `self: Point` is a copy. This part is done.
   - `match` binds references to payloads. In stage 1, it copies the payload.
3. **The core of the checker** (model sections 1 to 5): locals, branches, loops and fields, with the rules L1 to L5. Diagnostics get a second span ("still in use here"). This stage is done for the references that exist so far: parameters, local variables and `self`. `src/compiler/reference_checking` works on the control flow graphs. On 25,500 random programs it gave the same decision as the prototype. The tests of the checker take source code and check the outcome. They find each of 16 planted bugs.
4. **Signatures with places** (section 6): `-> stock.*.count`, `View[source]`, and names on types and functions. A call is a borrow through its arguments, and a function may move references inside one name. L6 checks each function body against its signature.
5. **Generics and strictness** (model section 10, and sections 1 and 2 of `linearity-and-allocators.md`): generic functions and structures, `linear`, "fields decide", the table of built-in types, `Discardable` and `Copyable`, and `defer`. L7 checks that nothing is forgotten. This stage needs no heap. A `linear structure` such as `Transaction` is enough to test it.
6. **The unsafe layer** (section 3 of `linearity-and-allocators.md`): `RawPointer<T>`, `RawAddress`, `unsafe` blocks, taking a linear value apart inside its own type, and an allocator in the runtime.
7. **Library containers for one allocator** (model section 7, and sections 5 and 6 of `linearity-and-allocators.md`): `Memory<T>`, `Box<T>`, `List<T>`, `String` and `File`. They are library code in the shape of the final design, with the lease fixed to one type.
8. **Errors and recursive types** (model sections 8 and 11): `!`, `try`, `errdefer`, and the folds that keep recursive paths finite. After this stage, the JSON parser and 1BRC run.
9. **Contracts and the lease** (sections 4 and 7 of `linearity-and-allocators.md`): `Lease`, `Memory<T, L>`, `Allocator`, and arenas. The lease arrives as one more type parameter on the containers of stage 7.
10. **Closures** (model section 9).
11. **Later: a WASM target.** Without a GC, LLVM's `wasm32` target needs only a small runtime: an allocator over linear memory, and WASI for I/O. The runtime interface for allocators and I/O should stay independent of the target from stage 6 on.

Changed on 2026-12-28. Before, the heap was stage 5 with `Box`, `List` and arenas built into the compiler, and generics came last together with closures. `Box` and `List` are now library code, so generics, `linear` and the unsafe layer come before them. Section 12 of `linearity-and-allocators.md` has the reasons.

Changed on 2026-12-29. Unions without references moved from stage 8 to stage 1, together with `match`. Fixed arrays joined stage 1. The differential test starts in stage 3, because without references the checker has almost nothing to reject. The stage numbers are the same as before.

Changed on 2026-12-31. Stage 1 got the steps 5 to 7. Slices moved from stage 7 to stage 2, because string literals need them. The built-in `text` type of the draft is gone, because a literal is only a slice of bytes.

## The rules to implement

1. **References:** `path-model.md`. It has seven general rules, L1 to L7. The checker must not contain a rule that the model does not explain.
2. **Types and syntax:** `reference-rules.md`, the rules marked `checker type`. Its section "Stages" maps topics to the stage numbers from before 2026-12-28. Its section "How the checker works" describes the old checker and is out of date.
3. **Strictness, generics, the unsafe layer, containers and allocators:** `linearity-and-allocators.md`. It is a sketch, and nothing in it has run in a checker. Where it differs from the two documents above, it is the newer one. It has no `^` on parameters and calls, and no built-in `Box` or `List`.

## What the checker needs from the control flow graphs

The checker sees only a few basic operations. The graphs must contain them, or the checker must be able to derive them.

| Operations | Stage |
|---|---|
| `borrow`, `copy`, `move`, `store`, the end of names, branches and merges | 3 |
| `call` with the places of its signature, `leave` at each return | 4 |
| `make`, `release` | 5 |
| `take` (for `replace` and `drain`) | 7 |
| `attempt` after each call that can fail | 8 |
| `create` | 9 |
| `bundle` for closures | 10 |

1. **Each value on its way gets a temporary.** The checker needs to know what a half-finished statement holds, for example when a `try` fails in the middle.
2. **Each exit is explicit.** For `return`, `fail` and `try`, the graph contains the deferred statements and the ends of all names, block by block.
3. **Internal names cannot be written in a program.** The prototype once confused a field called `own` with an internal step. A separate type for steps, instead of text, avoids that.
4. **Speed is open.** The prototype copies its state at each step, and the number of names grows with nested calls. One extreme expression took 21 seconds. The real checker needs a compact state from the start, for example numbers for paths and bit sets for locks.

## The oracle

The prototype keeps paying off if the real compiler can be compared against it.

1. The comparison is a tool during development. It is not part of the repository. Each case that it finds becomes a test with a name in the test suite.
2. A generator writes each random program in two forms: in Matcha syntax and in the syntax of the prototype.
3. Each program runs through the prototype checker, the real checker and the prototype interpreter.
   - Both checkers follow the same model. So a different verdict is a bug in one of them.
   - An acceptance by the real checker that the interpreter shows unsafe is a hole.
4. The programs come from three places: `src/generator.ts`, `src/growing-generator.ts`, and the hand-made programs in `examples/verdicts/`. The hand-made ones come first, because each one tests one point and says what must happen.
5. Each stage uses only programs that the compiler already supports. The generators cannot do that yet for early stages: `FUZZ_SLICES` only switches off slice 9 and later. So boxes, lists, closures and generics need switches too.
6. Random programs miss things. The prototype had two holes that a million programs did not show (see "Two holes in the new checker" in `FINDINGS.md`). So each rule in the real checker also gets a planted bug, as in `scripts/plant-bugs.mjs`, to see whether the tests in the test suite find it.

## Decisions still open

1. **When does the GC go?** Decided with the hybrid restart: the new compiler never has one.
2. **Array syntax.** The draft uses `List<T>` and `[]T`. The old `T[]` goes away in stage 1, and fixed arrays such as `[4]int` arrive.
3. **Multiple diagnostics.** One error at a time is enough to start.
4. **Automatic frees.** The prototype also has an automatic mode without `explicit frees;`. The plan is that the real compiler has only explicit frees.
5. **The name.** Matcha, or Ziel ("target" in German, close to Zig). A rename is cheapest now, before the new compiler has users.
6. **Errors before the heap, or after?** `allocate` can fail, so stage 7 wants `!` and `try` from stage 8. Either errors move in front of stage 6, or allocation stops the program at first and becomes fallible later. Suggested: errors first. Then `allocate` is fallible from its first day, and no library signature changes later.
7. **Where `defer` and `errdefer` go.** A linear value must be consumed on every path. Without them, stage 5 is painful to use. `defer` is in stage 5 for now, and `errdefer` comes with errors.
8. **Paths in results.** A path such as `-> stock.*.count` is a small gain over a result that names only an argument (open point 9 in `linearity-and-allocators.md`). Decide before stage 4. Leaving paths out is cheaper than removing them.
9. **The oracle for stages 5 to 7.** The prototype has no `linear`, no generic structures and no unsafe layer. Either it grows with these stages, or they have no oracle.
10. **Division.** `/` hides three decisions: division by zero, rounding, and the sign of the remainder. Suggested: named functions such as `divideTruncated` and `moduloFloored` for integers, and no `/` and `%`. `+`, `-` and `*` stay operators. There is no operator overloading.

## Rough size

| Part | Estimate |
|---|---|
| Stage 1 (front-end changes, control flow graphs, LLVM IR from them) | the largest step, about 3,000 to 4,000 lines with tests. This estimate is from before 2026-12-29, with a new type checker but without unions and fixed arrays. |
| The checker, stages 3 to 10 | about 3,000 lines with tests. The TypeScript checker has about 1,850 lines for the whole language, and it uses the type pass of the prototype. |
| Stages 6 and 7 (the unsafe layer and library containers) | runtime, library code and emission, about 2,000 lines. This estimate is from the older stage 5, with built-in containers. |
