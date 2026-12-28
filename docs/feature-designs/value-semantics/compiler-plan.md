# Plan: from the prototype to the real compiler

Date: 2026-12-20. Updated on 2026-12-23 for the path model and the notation with arrows and brackets. Updated on 2026-12-28 for a new order of the stages. Status: the hybrid restart is decided. The stages are a proposal.

## Where the compiler is today

`matcha-compiler/` is about 26,400 lines of Zig 0.17.1. It emits textual LLVM IR and links against a small runtime.

The pipeline (`src/compiler/pipeline.zig`):
1. Lexer.
2. Parser.
3. Module loader.
4. Semantic analysis: control-flow validation, name resolution, type checking, and runtime representation.
5. Lowering into side tables.
6. LLVM emission straight from the typed AST.

How far it is from the draft:

| Draft (`learning-matcha-systems-draft2.mt`) | Compiler today |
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
1. The new model needs an IR with control flow (a MIR) for the checker, for frees, and for `defer` and `errdefer`. Today LLVM IR is emitted straight from the AST, so moving to a MIR rewrites the 5,000-line backend (lowering and emission) anyway.
2. The backend is built around heap structures with identity and GC calls. Each step towards value semantics would touch all of it.
3. Every intermediate state would have to keep the GC, the identity semantics and the old tests working. That is compatibility code that gets deleted later.

**Why not restart fully.** The lexer, parser, module loader, diagnostics, CLI, linker integration and test helpers fit the new language almost unchanged. That is about 8,000 to 10,000 working, tested lines.

**What stays, and is extended:**
- lexer and parser, extended with references, generics, closures, `!` and `try`
- module loader
- diagnostics, extended with a second span
- CLI, toolchain and test helpers

**What is rebuilt:**
- name resolution and type checking, designed for references and generics from the start
- a new MIR with basic blocks
- the reference checker on the MIR, which follows `path-model.md`
- LLVM emission from the MIR, with explicit memory and no GC from the start

## How: a fork in the pipeline

The new compiler is a second path in the same pipeline, not a separate project.

1. **The fork point.** `src/compiler/pipeline.zig` gets a second path after the module loader. Both paths share the lexer, the parser, the AST and the module loader. The new path then runs new semantic analysis, then the MIR, then the checker, then new LLVM emission.
2. **Choosing a path.** A flag such as `matcha build --next` chooses the new path. The old code stays untouched and keeps working.
3. **New syntax in the shared front end.** The parser learns references, generics and closures. Zig switches must cover every node kind, so each old pass gets one branch per new kind that reports "not supported in the old compiler".
4. **Tests know their path.** The same code means different things on the two paths. For example, `val alias = original` aliases on the old path and copies on the new one. So every e2e test and example program says which path it belongs to.
5. **Name resolution.** Try to share the old resolver first. Fork it only when closures or generics need a different one.
6. **The end.** The old path is deleted once the new path can run the two programs in "When the old path goes".

The language surface is still small, with about 31 node kinds, so the cost of the fork stays low.

## When the old path goes

Two real programs decide it, not the old e2e tests. Those tests partly encode the old semantics, such as identity.

| Program | Today | Done when |
|---|---|---|
| JSON parser | `matcha-compiler/examples/todo-api-round-trip/json.mt` | It gives the same results as the old path on a fixed set of inputs, also for wrong input. |
| 1BRC | `matcha-compiler/examples/one-billion-row-challenge` | It prints `expected-output.txt` for `measurements.txt`. |

1. Both programs have a paper port here: `todo-api-round-trip.draft.mt` and `one-billion-row-challenge.draft.mt`. The ports still use the older syntax with `alias`. They must move to the syntax of `learning-matcha-systems-draft2.mt` first.
2. Both need lists, strings, unions and errors. The JSON parser also needs recursive types, and 1BRC needs file input. So both can work after stage 8. Neither needs closures, contracts or an arena. `List<T>` is library code from stage 7 on.
3. Proposal: 1BRC must not get slower. The old path takes 102 seconds for the full input.
4. Proposal: the e2e tests that still make sense must pass too. The others are rewritten or deleted.

## Stages

Each stage ends with working programs, e2e tests, and the differential test against the prototype (see "The oracle"). The first stage keeps the time without a working compiler short.

1. **A thin path from end to end.** Integers, booleans, plain structures by value, functions, `if` and loops go through the new type checker, the MIR and LLVM emission, with no heap. The oracle runs from this stage on.
2. **References.**
   - Syntax and types for `*T`, `&T`, `*x`, `&x` and `.*`.
   - `*` is a prefix in expression position and multiplication between operands, so the parser can tell them apart.
   - `moving` arrives here, because a `&T` cannot be copied.
3. **The core of the checker** (model sections 1 to 5): locals, branches, loops and fields, with the rules L1 to L5. Diagnostics get a second span ("still in use here").
4. **Signatures with places** (section 6): `-> stock.*.count`, `View[source]`, and names on types and functions. A call is a borrow through its arguments, and a function may move references inside one name. L6 checks each function body against its signature.
5. **Generics and strictness** (model section 10, and sections 1 and 2 of `linearity-and-allocators.md`): generic functions and structures, `linear`, "fields decide", the table of built-in types, `Discardable` and `Copyable`, and `defer`. L7 checks that nothing is forgotten. This stage needs no heap. A `linear structure` such as `Transaction` is enough to test it.
6. **The unsafe layer** (section 3 of `linearity-and-allocators.md`): `RawPointer<T>`, `RawAddress`, `unsafe` blocks, taking a linear value apart inside its own type, and an allocator in the runtime.
7. **Library containers for one allocator** (model section 7, and sections 5 and 6 of `linearity-and-allocators.md`): `Memory<T>`, `Box<T>`, `List<T>`, slices, `String` and `File`. They are library code in the shape of the final design, with the lease fixed to one type.
8. **Errors, unions and recursive types** (model sections 8 and 11): `!`, `try`, `errdefer`, `match`, and the folds that keep recursive paths finite. After this stage, the JSON parser and 1BRC run, and the old path goes.
9. **Contracts and the lease** (sections 4 and 7 of `linearity-and-allocators.md`): `Lease`, `Memory<T, L>`, `Allocator`, and arenas. The lease arrives as one more type parameter on the containers of stage 7.
10. **Closures** (model section 9).
11. **Later: a WASM target.** Without a GC, LLVM's `wasm32` target needs only a small runtime: an allocator over linear memory, and WASI for I/O. The runtime interface for allocators and I/O should stay independent of the target from stage 6 on.

Changed on 2026-12-28. Before, the heap was stage 5 with `Box`, `List` and arenas built into the compiler, and generics came last together with closures. `Box` and `List` are now library code, so generics, `linear` and the unsafe layer come before them. Section 12 of `linearity-and-allocators.md` has the reasons.

## The rules to implement

1. **References:** `path-model.md`. It has seven general rules, L1 to L7. The checker must not contain a rule that the model does not explain.
2. **Types and syntax:** `reference-rules.md`, the rules marked `checker type`. Its section "Stages" maps topics to the stage numbers from before 2026-12-28. Its section "How the checker works" describes the old checker and is out of date.
3. **Strictness, generics, the unsafe layer, containers and allocators:** `linearity-and-allocators.md`. It is a sketch, and nothing in it has run in a checker. Where it differs from the two documents above, it is the newer one. It has no `^` on parameters and calls, and no built-in `Box` or `List`.

## What the checker needs from the MIR

The checker sees only a few basic operations. The MIR must contain them, or the checker must be able to derive them.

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
2. **Each exit is explicit.** For `return`, `fail` and `try`, the MIR contains the deferred statements and the ends of all names, block by block.
3. **Internal names cannot be written in a program.** The prototype once confused a field called `own` with an internal step. A separate type for steps, instead of text, avoids that.
4. **Speed is open.** The prototype copies its state at each step, and the number of names grows with nested calls. One extreme expression took 21 seconds. The real checker needs a compact state from the start, for example numbers for paths and bit sets for locks.

## The oracle

The prototype keeps paying off if the real compiler can be compared against it.

1. Add `matcha check --format json` to the compiler. It prints "accepted", or the general rule, line and message.
2. Add a printer to the prototype that writes its programs in real Matcha syntax. `?` becomes a built-in `unknown()` that a test mode of the compiler accepts.
3. A differential test runs each program through the prototype checker, the real checker and the prototype interpreter.
   - Both checkers follow the same model. So a different verdict is a bug in one of them.
   - An acceptance by the real checker that the interpreter shows unsafe is a hole.
4. The programs come from three places: `src/generator.ts`, `src/growing-generator.ts`, and the hand-made programs in `examples/verdicts/`. The hand-made ones come first, because each one tests one point and says what must happen.
5. Each stage uses only programs that the compiler already supports. The generators cannot do that yet for early stages: `FUZZ_SLICES` only switches off slice 9 and later. So boxes, lists, closures and generics need switches too.
6. Random programs miss things. The prototype had two holes that a million programs did not show (see "Two holes in the new checker" in `FINDINGS.md`). So each rule in the real checker also gets a planted bug, as in `scripts/plant-bugs.mjs`, to see whether the tests find it.

## Decisions still open

1. **When does the GC go?** Decided with the hybrid restart: the new compiler never has one.
2. **Array syntax.** The draft uses `List<T>` and `[]T`. The old `T[]` goes away with the old backend.
3. **Multiple diagnostics.** One error at a time is enough to start.
4. **Automatic frees.** The prototype also has an automatic mode without `explicit frees;`. The plan is that the real compiler has only explicit frees.
5. **The name.** Matcha, or Ziel ("target" in German, close to Zig). A rename is cheapest now, before the new compiler has users.
6. **Errors before the heap, or after?** `allocate` can fail, so stage 7 wants `!` and `try` from stage 8. Either errors move in front of stage 6, or allocation stops the program at first and becomes fallible later. Suggested: errors first. Then `allocate` is fallible from its first day, and no library signature changes later.
7. **Where `defer` and `errdefer` go.** A linear value must be consumed on every path. Without them, stage 5 is painful to use. `defer` is in stage 5 for now, and `errdefer` comes with errors.
8. **Paths in results.** A path such as `-> stock.*.count` is a small gain over a result that names only an argument (open point 9 in `linearity-and-allocators.md`). Decide before stage 4. Leaving paths out is cheaper than removing them.
9. **The oracle for stages 5 to 7.** The prototype has no `linear`, no generic structures and no unsafe layer. Either it grows with these stages, or they have no oracle.

## Rough size

| Part | Estimate |
|---|---|
| Stage 1 (new type checker core, MIR, LLVM emission from the MIR) | the largest step, about 3,000 to 4,000 lines with tests |
| The checker, stages 3 to 10 | about 3,000 lines with tests. The TypeScript checker has about 1,850 lines for the whole language, and it uses the type pass of the prototype. |
| Stages 6 and 7 (the unsafe layer and library containers) | runtime, library code and emission, about 2,000 lines. This estimate is from the older stage 5, with built-in containers. |
