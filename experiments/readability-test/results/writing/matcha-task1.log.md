# Matcha task 1 log

Rounds: 1

## Rounds

1. Verdict: `checker: accepted`, `interpreter: no violation on any path (1024 runs)`, final values `value = 1`. Change: none, this was the first version.

## Final version

`matcha-task1.mt` is the same as `matcha-task1.round-1.mt`. It passes both the checker and the interpreter.

## What was hard

The primer has no example of a parameter that is a whole list, so I had to choose between `*List<int>` and a slice `[]int`. I chose slices, because the primer shows `items(list)` passed to a function with the arrow `-> values[_]`. The syntax for two arrows into slice elements (`-> first[_], second[_]`) was a guess from the `-> first.*, second.*` example, and it worked. Ordering the appends after the last read of the result was direct from the "in use until its last use" rule.
