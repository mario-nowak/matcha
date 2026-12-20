# Matcha writing log, round 2

## Task 1: find or append

Rounds: 1.

1. Round 1: `checker: accepted`, `interpreter: no violation on any path`, `total = 173`. First version, no change.

Final version passes. When every `?` is false, the list holds 1, 5, 9, 120, 8 and 30, and the sum of all elements is 173. The result of `findOrAppend` is a `&int -> list.*` into the list, and the program writes the list through it. I kept the first shape: an early `return element;` inside the `for` loop over `mutableItems(list.*)`, then `append`. Arrows: 1.

What was hard: the primer has no length function, so I could not name the new last element directly. I counted the elements in the search loop and returned `&grown[count]` from a fresh write slice. The result is still a reference, but the index is a workaround.

## Task 2: tokens that borrow from their input

Rounds: 2.

1. Round 1: `rejected by type at line 12: 'buffer' is declared twice`. The parameter of `lex` and the top-level list had the same name.
2. Round 2: `checker: accepted`, `interpreter: no violation on any path`. I renamed the parameters to `inputView` and `bufferView`.

Final version passes. `firstSlotValue = 10`, `firstSum = 4`, `secondSum = 4`, `secondSlotValue = 10`. `lex` takes two read slices and returns `Lexed { token -> inputView[_], slot -> bufferView[_] }`. Arrows: 2, one per field of `Lexed`. I did not split any value only for the checker.

What was hard: only the rule that every name in the whole program must be unique. I was not sure whether a nested structure field needs one arrow per inner field, so I gave one arrow per outer field, and the checker accepted it.

## Task 3: callbacks

Rounds: 2.

1. Round 1: `rejected by type at line 16: 'counter' is declared twice`. The parameter of `addTwice` and the top-level counter had the same name.
2. Round 2: `checker: accepted`, `interpreter: no violation on any path`. I renamed the parameter to `total`.

Final version passes. `readValue = 13`, `counter = 0`. `addTwice` makes the closure `[^total] (amount: int) => { total.* = total.* + amount; }` and passes it as `&adder` to `callTwice`. `latest` has the arrow `-> source.*`. Arrows: 1.

What was hard: the closure in `addTwice` must move the write reference in with `[^total]`, because a closure captures the whole name. Without the primer's explicit hint, I would have written a plain closure first. The unique-name rule cost one round again.

## Task 4: a function that stores a reference into a parameter

Rounds: 1.

1. Round 1: `checker: accepted`, `interpreter: no violation on any path`, `low = 2`, `high = 5`, `threshold = 10`, `sum = 7`. First version, no change.

Final version passes and gives the expected sum 7 when every `?` is false. The signature is `keepIfAbove(kept: &List<&int> -> value.*, value: &int, limit: *int)`. `threshold` is set to 10 while the list is still used. Arrows: 1.

What was hard: the loop over a list of write references gives a reference to a reference, so the write is `target.*.* = target.*.* + 1`. The primer does not show this double dereference, but it followed from the rules.
