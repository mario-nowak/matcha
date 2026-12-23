# Reference checker prototype

A throwaway prototype that tests whether the reference rules in `docs/feature-designs/value-semantics/learning-matcha-systems-draft2.mt` are sound. It is not part of the compiler.

## The rules

The checker follows the short model in `docs/feature-designs/value-semantics/path-model.md`. It has seven general rules, L1 to L7. If a program breaks the checker, the model changes first and the code second. A fix that the model cannot explain is not added.

An older checker followed the rules R1 to R59 in `RULES.md`. It was removed on 2026-12-22. `FINDINGS.md` tells why, and what changed. `docs/feature-designs/value-semantics/reference-rules.md` describes the old rules by topic. Its rules about types and syntax still apply, and `scripts/spec-examples/verify.sh` checks the verdict of every example in it.

## Method

1. `path-model.md` states the general rules. Every rejection names its rule.
2. The checker translates a program into basic operations and applies the rules to each one. It accepts a program, or rejects it with a rule and a line.
3. The interpreter runs the same program on a concrete model of memory. It reports real errors: a read of a freed cell, or a write while another live reference exists. It shares no logic with the checker.
4. fast-check generates small random programs and compares the two verdicts. It shrinks each failure to a minimal program.

| Checker | Interpreter | Meaning |
|---|---|---|
| accepted | error | A hole in the rules. |
| rejected | no error | The rules are too strict at this spot. |
| accepted | no error | Correct. |
| rejected | error | Correct. |

5. Every hole becomes an example in `examples/verdicts/`, and the story goes into `FINDINGS.md`.

Four things attack the checker:

1. `npm run fuzz` checks whole random programs. Most of them have a conflict early.
2. `node scripts/hunt.mjs [seed] [seconds]` grows random programs along the border of what the checker accepts. It stops at the first program that breaks.
3. `examples/verdicts/` holds small programs made by hand. The first line of each says what the checker must answer, and why.
4. `node scripts/plant-bugs.mjs [seconds] [part of a name]` plants bugs in copies of the checker. It shows whether points 2 and 3 find them. A bug that nothing finds means that the attack is too weak there.

## Slices

The language grew in slices. `FINDINGS.md` starts with a summary.

1. Locals, `*`, `&`, blocks, and the lock rule
2. Branches and loops
3. Structures and fields, and the chain rule through fields
4. Functions with places in their signatures
5. Heap values, moves, and `Box`
6. Slices and lists, and `[_]`
7. Closures
8. Generics
9. Explicit frees, files, `defer`, `drain` and `replace`
10. Arenas and `new` places
11. Early exits, `fail`, `try` and `errdefer`
12. Unions and `match`
13. Recursion
14. Precise call results
15. Closures that capture places
16. Recursive structures
17. Closures that leave a call
18. Direct borrows keep their path

## Use

Run every command in this folder. The project needs Node 24, which can run TypeScript files directly.

1. Install once:

```bash
nvm use && npm install
```

2. Check one program of your own. Write it in a `.mt` file, as in `examples/case-seven.mt`.

```bash
npm run check -- examples/case-seven.mt
```

The command prints the checker's verdict and the interpreter's verdict. It exits with code 1 if the checker accepts a program that breaks at run time.

3. Pick a path through `?` conditions with a second argument. Each letter is one `?` in the order the program reaches them: `t` for true, `f` for false. Without the argument, every `?` is false.

```bash
npm run check -- examples/case-seven.mt t
```

4. Run all tests, including 2,000 generated programs:

```bash
npm test
```

5. Fuzz. The default is 1,000,000 programs, about 25 minutes in one process. Set `FUZZ_RUNS` for fewer.

```bash
npm run fuzz
```

```bash
FUZZ_RUNS=20000 npm run fuzz
```

`FUZZ_ARENAS=0` leaves out the arena operations of slice 10. `FUZZ_SLICES=11` (or 12) leaves out the later slices.

A failure prints the shrunk program, the `?` choices and the interpreter's error.

6. Fuzz on all CPU cores. The command starts one process per core. Each process gets its own random seed and an equal part of the programs. The default is 1,000,000 programs in total, about 6 minutes on 12 cores.

```bash
npm run fuzz:parallel
```

```bash
npm run fuzz:parallel -- --runs 200000 --workers 4
```

`--runs` (or `FUZZ_RUNS`) sets the total. `--workers` sets the number of processes. `FUZZ_SLICES` and `FUZZ_ARENAS` go to every process.

The command prints a line when a process finishes. At the first failure, it stops the other processes. It prints the seed, the shrunk program, the `?` choices, the interpreter's error and a command that repeats the failing process alone:

```bash
FUZZ_SEED=1145507864 FUZZ_RUNS=16667 npm run fuzz
```

7. Type check:

```bash
npm run typecheck
```

## Language

The language is a small model of the draft, not real Matcha. `RULES.md` lists its syntax per slice. The main differences:

1. `?` is a condition with an unknown value. There are no real conditions, no `match` and no `try`.
2. Functions are declared with `item`, as in the draft, but structures need a capitalized name.
3. `Box(value)`, `List(value)`, `append`, `items` and `mutableItems` are built in. An arena is not: `src/library.ts` declares it with trusted functions, and each program that uses one contains these lines. A box is read with `.*`, not `get()`.
4. A value of a list is read through a slice: `val view = items(list); val x = view[0];`. `items(list)[0]` does not parse.

## Changing the rules

1. Change `path-model.md`.
2. Change the code. Name the general rule in the rejection.
3. Add a program to `examples/verdicts/`, and a bug to `scripts/plant-bugs.mjs`.
4. Run `scripts/hunt.mjs` and `npm run fuzz`. Keep `src/interpreter.ts` independent of the rules: it must not read the model or the checker.
5. Write what you found in `FINDINGS.md`.

## Files

| File | Content |
|---|---|
| `src/parser.ts`, `src/printer.ts`, `src/ast.ts` | The language |
| `src/types.ts` | The type pass, including `Copyable` and the rules for arrows and brackets |
| `src/signatures.ts` | What a signature says: which references share a name, and which places a name stands for |
| `src/random-places.ts` | Random names for the types and signatures of generated programs |
| `src/operations.ts` | Translates each function body into a graph of basic operations |
| `src/paths.ts` | Paths to places, and the folds of recursive types |
| `src/library.ts` | The arena, written in the language itself |
| `src/checker.ts` | Applies the general rules to the operations |
| `src/interpreter.ts` | The run-time model of memory, written without the rules |
| `src/generator.ts` | Whole random programs for `npm run fuzz` |
| `src/growing-generator.ts` | Random programs that grow along the border of what the checker accepts |
| `tests/differential.test.ts` | The comparison of checker and interpreter |
| `scripts/check.ts` | `npm run check` |
