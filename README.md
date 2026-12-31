# Matcha

[![CI](https://github.com/mario-nowak/matcha/actions/workflows/ci.yml/badge.svg)](https://github.com/mario-nowak/matcha/actions/workflows/ci.yml)

<p align="center">
  <img src="./assets/matcha-1024.png" alt="Matcha logo" width="180" />
</p>

Matcha is an experimental compiled programming language. The project is still early in development, but it already includes a real compiler, runtime, and CLI capable of producing native binaries from Matcha source code.

## What Matcha looks like

> [!IMPORTANT]
> The compiler on `main` is being rebuilt without a garbage collector. Until then, it has string literals but no operations that build new strings, no growable arrays, and no input or output except `printInt` and `printString`. For the complete language, use [release 0.4.0](https://github.com/mario-nowak/matcha/releases/tag/matcha-compiler-v0.4.0) and the examples in its tag.

This is [`matcha-compiler/examples/shapes.mt`](./matcha-compiler/examples/shapes.mt):

```matcha
item { printInt } = import "builtin";

item Size = structure {
    width: i64;
    height: i64;
};

item Shape = union {
    Empty,
    Square: i64,
    Rectangle: Size,

    item area(self: Shape): i64 = match self {
        .Empty => 0,
        .Square(side) => side * side,
        .Rectangle(size) => size.width * size.height,
    };
};

item main(): unit = {
    val shapes: [3]Shape = [.Square(2), .Rectangle(.{ width = 3, height = 4 }), .Empty];
    var total_area = 0;
    for shape in shapes {
        total_area += shape.area();
    }
    printInt(total_area);

    val original = Size { width = 1, height = 2 };
    var copied = original;
    copied.width = 9;
    printInt(original.width);
};
```

## Start here

- [Matcha goals](./docs/goals.md) explains why the language exists, what it optimizes for, and what it intentionally does not try to be.
- [learning-matcha.mt](https://github.com/mario-nowak/matcha/blob/matcha-compiler-v0.4.0/matcha-compiler/examples/learning-matcha.mt) is a runnable tour of the language in release 0.4.0.

> [!WARNING]
> Matcha is early-stage software. The language, compiler, runtime, CLI, and tooling may all change significantly.

## Quick try on macOS

### 1. Optional: install the VS Code extension

Install [Matcha Language Support](https://marketplace.visualstudio.com/items?itemName=mario-nowak.matcha-lang) from the Visual Studio Marketplace for syntax highlighting and basic editor integration.

### 2. Install the compiler

```sh
brew tap mario-nowak/tap
brew install mario-nowak/tap/matcha-lang
```

If `clang` is not available yet, install Xcode Command Line Tools:

```sh
xcode-select --install
```

### 3. Clone the repository and run an example

```sh
git clone --branch matcha-compiler-v0.4.0 https://github.com/mario-nowak/matcha.git
cd matcha/matcha-compiler
matcha run examples/learning-matcha.mt
```

For full setup, source builds, and compiler usage, see [`matcha-compiler/README.md`](./matcha-compiler/README.md).

## Current status

Today, the compiler on `main` supports:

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
- LLVM IR emission and native binary generation

The documented compiler setup is currently macOS-first.

## What is in this repository?

This repository is a monorepo with two main parts:

- [`matcha-compiler/`](./matcha-compiler), which contains compiler, runtime, CLI, tests, and example programs
- [`tooling/ide-extensions/vs-code-extension/`](./tooling/ide-extensions/vs-code-extension), which provides a VS Code extension with syntax highlighting and basic editor support

## Monorepo layout

```text
.
├── matcha-compiler/                     # compiler, runtime, examples, tests
├── tooling/ide-extensions/
│   └── vs-code-extension/              # VS Code extension
└── assets/                             # logos and project assets
```

## Suggested starting points

- [`matcha-compiler/README.md`](./matcha-compiler/README.md) for compiler setup, commands, and development workflow
- [`docs/compiler-releases.md`](./docs/compiler-releases.md) for compiler release setup and operation
- [`matcha-compiler/examples/learning-matcha.mt`](./matcha-compiler/examples/learning-matcha.mt) for a guided tour of the currently implemented language
- [`matcha-compiler/examples/aoc-2024-01.mt`](./matcha-compiler/examples/aoc-2024-01.mt) for Advent of Code-style parsing and array processing
- [`matcha-compiler/examples/customer-import-audit.mt`](./matcha-compiler/examples/customer-import-audit.mt) for a more domain-shaped example using structures, unions, and `match`
- [`tooling/ide-extensions/vs-code-extension/README.md`](./tooling/ide-extensions/vs-code-extension/README.md) for VS Code extension documentation
