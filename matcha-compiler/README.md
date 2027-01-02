# Matcha Compiler

`matcha-compiler` is the current reference compiler for Matcha.

It is still early in development, but it already reads `.mt` source files, parses and analyzes them, emits LLVM IR, and links that IR together with the Matcha runtime into a native executable. The final native link step is performed through `clang`.

> [!IMPORTANT]
> The compiler on `main` is being rebuilt without a garbage collector. Until then, it has string literals but no operations that build new strings, no growable arrays, and no input or output except `printInt` and `printString`. For the complete language, use [release 0.4.0](https://github.com/mario-nowak/matcha/releases/tag/matcha-compiler-v0.4.0) and the examples in its tag.

> [!WARNING]
> This compiler is still experimental. Matcha is currently best understood as a fast-moving `v0.4.0` hobby language project rather than a stable platform.

## What this package contains

This directory contains:

- the Matcha CLI
- the compiler frontend and semantic analysis pipeline
- LLVM IR codegen
- native build and run orchestration
- the Matcha runtime library
- unit and end-to-end tests
- example Matcha programs

## Currently implemented

The current compiler supports:

- a `main` item as the start of the program
- `val` and `var`
- the integer types `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and `u64`, where an overflow stops the program
- `boolean`, `unit`, and `never`
- fixed arrays such as `[4]i64`, with indexing and `length`
- string literals as read-only slices of bytes, `[]u8`, with indexing, `length`, `for`, and parts such as `text[2..5]`
- byte literals such as `'{'` for one ASCII character, which are a `u8`
- read references `*T` and write references `&T` for parameters, local variables, and method receivers, with a checker that rejects a write while a reference is in use and a reference that outlives its target
- structures with fields, methods, and type functions
- tagged unions with payloads, methods, and type functions
- structures, unions, and arrays as plain values: an assignment copies them, and `==` compares their contents
- `if`, `while`, `for`, `loop`, and `match`, including exhaustive pattern matching on unions
- short-circuiting `and` and `or`
- modules
- the built-in `printInt` and `printString`

For the most accurate view of what works today, use the examples in [`examples/`](./examples) and the tests in [`tests/e2e/`](./tests/e2e).

## Quick start

### Install released compiler with Homebrew tap

On macOS:

```sh
brew tap mario-nowak/tap
brew install mario-nowak/tap/matcha-lang
matcha --help
```

Then try an example program from this repository:

```sh
git clone --branch matcha-compiler-v0.4.0 https://github.com/mario-nowak/matcha.git
cd matcha/matcha-compiler
matcha run examples/learning-matcha.mt
```

If `clang` is not available yet, install Xcode Command Line Tools:

```sh
xcode-select --install
```

### Build compiler from source

From `matcha-compiler/` on macOS:

```sh
brew install mise llvm@20
mise trust
mise install
mise run build
./zig-out/bin/matcha run examples/shapes.mt
```

## macOS setup

The documented source-build setup path currently targets macOS and uses Homebrew plus `mise`.

### 1. Install system dependencies

```sh
brew install mise llvm@20
```

### 2. Trust the repository tool configuration

```sh
cd matcha-compiler
mise trust
```

### 3. Install the declared toolchain

```sh
mise install
```

That gives you:

- `zig 0.17.1`
- Homebrew LLVM 20 on `PATH`
- `clang` and LLVM tools for linking and IR workflows

## Installing the released compiler manually

If you prefer release artifacts instead of Homebrew, download the latest compiler release from GitHub and extract it so that the bundled layout stays intact:

```text
bin/matcha
lib/libmatcha_runtime.a
```

`matcha` also expects `clang` on `PATH`. Release 0.4.0 and older also need `bdw-gc` from Homebrew.

After extraction, verify the install with:

```sh
matcha --help
```

## Building the compiler

From `matcha-compiler/`:

```sh
mise run build
```

Equivalent raw Zig command:

```sh
zig build
```

The built compiler binary is placed at:

```text
zig-out/bin/matcha
```

## Using the compiler

Show CLI help:

```sh
./zig-out/bin/matcha --help
```

Emit LLVM IR:

```sh
./zig-out/bin/matcha emit examples/shapes.mt
```

By default, this writes:

```text
examples/shapes-llvm-codegen.ll
```

Build a native binary:

```sh
./zig-out/bin/matcha build examples/shapes.mt
./examples/shapes
```

By default, `build` writes a binary next to the source file using the source stem as the output path.

Build to an explicit output path:

```sh
./zig-out/bin/matcha build examples/shapes.mt --output ./tmp/shapes
./tmp/shapes
```

Compile and run in one step:

```sh
./zig-out/bin/matcha run examples/shapes.mt
```

Write the control flow graph of each function as text:

```sh
./zig-out/bin/matcha emit --control-flow-graphs examples/shapes.mt
```

## Common development commands

Using `mise` tasks:

```sh
mise run check          # compile-check the project
mise run format         # format the Zig code of the compiler
mise run build          # build the compiler and runtime
mise run test-compiler  # run Zig unit/integration tests wired through build.zig
mise run e2e            # run end-to-end tests
mise run test           # run compiler tests and e2e tests
mise run verify         # lint + build + compiler tests + e2e
mise run checkfix       # format, then run full verification
mise run build-compiler # optimized `fast` build
```

Raw Zig equivalents:

```sh
zig build check
zig build format
zig build
zig fmt --check .
zig build test --summary all
zig build e2e --summary all
```

## Code format

`zig fmt` decides the layout of the Zig code, but not where braces, trailing commas and blank lines go. [`tools/zig_code_formatter`](tools/zig_code_formatter) adds these and then uses the layout of `zig fmt`:

- The body of an `if`, `while` or `for` statement is always in braces. So is a `return`, `break` or `continue` after `orelse` or `catch`, or in an `if` value.
- These go below each other: two or more parameters of a function, four or more arguments of a call, four or more fields of a structure value, and three or more values of a `switch` case.
- A `return` has a blank line above it, except as the first statement of its block. In a block inside a function, such as the body of an `if`, one statement can stand directly above it.
- A guard, which is an `if` that ends with an exit, has a blank line below it.
- A line has at most 120 characters. The formatter splits calls, structure values, conditions and `if` values. It reports a line that it cannot split. Text and comments can be longer.

`zig build format` changes the files. `zig build check-format` only reports what does not fit.

## Tests

The test suite covers both internal compiler behavior and real compile-and-run workflows.

For test-writing conventions and assertion style, see [`docs/testing-conventions.md`](../docs/testing-conventions.md).

- `zig build test --summary all` runs unit and integration tests through `build.zig`
- `zig build e2e --summary all` runs end-to-end tests against real Matcha source programs
- `mise run test` runs the full local test workflow
- `mise run verify` runs the same local verification sequence expected by CI

Run end-to-end tests with:

```sh
mise run e2e
```

or:

```sh
zig build e2e --summary all
```

## How the pipeline works today

At a high level:

1. `src/cli/` parses commands such as `emit`, `build`, and `run`
2. `src/compiler/` lexes, parses, performs semantic analysis, turns each function into a control flow graph, and renders LLVM IR
3. `src/toolchain/` takes the emitted IR and performs the native link/run workflow
4. `runtime/` provides the runtime functions linked into compiled programs
5. the final link step combines:
   - emitted LLVM IR
   - static `libmatcha_runtime.a`
6. the result is a native executable

Command behavior:

- `matcha emit` → compiler only, writes LLVM IR to disk
- `matcha build` → compiler plus native link step, produces a binary
- `matcha run` → compiler plus native link step plus process execution, using temporary artifacts

## Repository layout

```text
matcha-compiler/
├── src/
│   ├── cli/            # command parsing and CLI execution
│   ├── compiler/       # lexer, parser, semantic analysis, control flow graphs, LLVM IR
│   └── toolchain/      # native build/run orchestration and linking
├── runtime/            # Matcha runtime linked into compiled programs
├── tests/
│   └── e2e/            # end-to-end tests over real Matcha programs
├── examples/           # sample Matcha source programs
├── build.zig           # Zig build graph
└── .mise.toml          # local toolchain and task definitions
```

## Examples

[`shapes.mt`](./examples/shapes.mt) shows what the compiler supports today.

Two larger programs in [`examples/`](./examples) do not compile at the moment. They are the goal of the rebuild:

- [`todo-api-round-trip/`](./examples/todo-api-round-trip), a JSON parser with an API client
- [`one-billion-row-challenge/`](./examples/one-billion-row-challenge)

## Notes

- The documented setup currently targets macOS.
- The final native link step currently shells out to `clang`.
