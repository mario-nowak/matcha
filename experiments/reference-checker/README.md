# Reference checker prototype

A throwaway prototype that tests whether the reference rules in `docs/feature-designs/value-semantics/learning-matcha-systems-draft2.mt` are sound. It is not part of the compiler.

## Method

1. `RULES.md` lists the rules with numbers. Every check in the code names its rule.
2. The checker applies the rules at compile time. It accepts a program, or rejects it with a rule number and a line.
3. The interpreter runs the same program on a concrete model of memory. It reports real errors: a read of a freed cell, or a write while another live reference exists. It shares no logic with the checker.
4. fast-check generates small random programs and compares the two verdicts. It shrinks each failure to a minimal program.

| Checker | Interpreter | Meaning |
|---|---|---|
| accepted | error | A hole in the rules. |
| rejected | no error | The rules are too strict at this spot. |
| accepted | no error | Correct. |
| rejected | error | Correct. |

5. Every hole becomes a regression test in `tests/`, and the rule fix goes into `FINDINGS.md`.

## Slices

Each slice goes through the whole loop before the next one starts. A slice is done when 100,000 generated programs find no hole.

1. Locals, `*`, `&`, blocks, and the lock rule
2. Branches and loops
3. Structures and fields, and the chain rule through fields
4. Functions with arrows
5. Heap values, moves, and `Box`
6. Slices and lists, and `[_]`
7. Closures
8. Generics

## Commands

```bash
npm test
```

```bash
npm run typecheck
```
