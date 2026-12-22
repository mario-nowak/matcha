# Plan: from the prototype to the real compiler

Date: 2026-12-20. Status: the hybrid restart is decided. The stages are a proposal.

## Where the compiler is today

`matcha-compiler/` is about 26,400 lines of Zig 0.15.1. It emits textual LLVM IR and links against a small runtime.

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
| `*T`, `&T`, `[]T`, `.*`, arrows | No references. `*` is only multiplication, and arrays are written `T[]`. |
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
- the reference checker on the MIR, ported from `experiments/reference-checker`
- LLVM emission from the MIR, with explicit memory and no GC from the start

## How: a fork in the pipeline

The new compiler is a second path in the same pipeline, not a separate project.

1. **The fork point.** `src/compiler/pipeline.zig` gets a second path after the module loader. Both paths share the lexer, the parser, the AST and the module loader. The new path then runs new semantic analysis, then the MIR, then the checker, then new LLVM emission.
2. **Choosing a path.** A flag such as `matcha build --next` chooses the new path. The old code stays untouched and keeps working.
3. **New syntax in the shared front end.** The parser learns references, generics and closures. Zig switches must cover every node kind, so each old pass gets one branch per new kind that reports "not supported in the old compiler".
4. **Tests know their path.** The same code means different things on the two paths. For example, `val alias = original` aliases on the old path and copies on the new one. So every e2e test and example program says which path it belongs to.
5. **Name resolution.** Try to share the old resolver first. Fork it only when closures or generics need a different one.
6. **The end.** The old path is deleted once the new path passes every e2e test that still applies. Tests that rely on identity semantics are rewritten or deleted.

The language surface is still small, with about 31 node kinds, so the cost of the fork stays low.

## Stages

Each stage ends with working programs, e2e tests, and the differential test against the prototype (see "The oracle"). The first stage keeps the time without a working compiler short.

1. **A thin path from end to end.** Integers, booleans, plain structures by value, functions, `if` and loops go through the new type checker, the MIR and LLVM emission, with no heap. The oracle runs from this stage on.
2. **References.**
   - Syntax and types for `*T`, `&T`, `*x`, `&x` and `.*`.
   - `*` is a prefix in expression position and multiplication between operands, so the parser can tell them apart.
3. **The checker, first part (prototype slices 1 to 3):** locals, branches, loops, fields, and the general rules L1 to L5 of `path-model.md`, on the MIR. Diagnostics get a second span ("still in use here").
4. **Functions with arrows (slices 4 and 14).**
5. **Heap memory, explicit from the start (slices 5, 6, 9 and 10):** allocators, `Box`, `List`, slices, `String`, `free`, `defer` and arenas.
6. **Errors, unions and recursion (slices 11, 12, 13 and 16).**
7. **Closures and generics (slices 7, 8 and 15).**
8. **Later: a WASM target.** Without a GC, LLVM's `wasm32` target needs only a small runtime: an allocator over linear memory, and WASI for I/O. The runtime interface for allocators and I/O should stay independent of the target from stage 5 on.

## The rules to implement

`path-model.md` states the rules for references: seven general rules and the operations that the MIR must give the checker. `reference-rules.md` states the rules about types and syntax, with examples. Its section "Stages" maps topics to the stages above. Its section "How the checker works" describes the old checker and is out of date.

## The oracle

The prototype keeps paying off if the real compiler can be compared against it.

1. Add `matcha check --format json` to the compiler. It prints "accepted", or the rule, line and message.
2. Add a printer to the prototype that writes its generated programs in real Matcha syntax. `?` becomes a built-in `unknown()` that a test mode of the compiler accepts.
3. A differential test runs each generated program through the prototype checker, the real checker and the prototype interpreter.
   - A different verdict between the two checkers is a bug in one of them.
   - An acceptance by the real checker that the interpreter shows unsafe is a hole.
4. Each stage enables only the generator features that the compiler already supports, through the existing `FUZZ_SLICES` gates.

## Decisions still open

1. **When does the GC go?** Decided with the hybrid restart: the new compiler never has one.
2. **Array syntax.** The draft uses `List<T>` and `[]T`. The old `T[]` goes away with the old backend.
3. **Multiple diagnostics.** One error at a time is enough to start.
4. **The name.** Matcha, or Ziel ("target" in German, close to Zig). A rename is cheapest now, before the new compiler has users.

## Rough size

| Part | Estimate |
|---|---|
| Stage 1 (new type checker core, MIR, LLVM emission from the MIR) | the largest step, about 3,000 to 4,000 lines with tests |
| Stage 3 (checker, first part) | about 1,500 lines. The TypeScript checker is 2,000 lines for all sixteen slices. |
| Stage 5 (heap memory) | runtime, library code and emission, about 2,000 lines |
