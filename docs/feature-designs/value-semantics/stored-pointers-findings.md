---
author: claude
status: draft
---

# Stored pointers: findings from the design discussion

This record keeps the reasoning of a design discussion on 2026-12-16 and 2026-12-17 about `learning-matcha-systems.draft.mt`. Nothing here is final. Each point says whether it was agreed, suggested, or left open.

## 1. Where the systems draft does not fit together

A review of the draft found the core coherent on one thread: one owner, aliases that cannot be stored, the minimal alias rule, and `&` and `^` parameters. The seams between the features are not coherent yet:

1. `alias` means two things. It is a second name for a place (`alias task = tasks[0]`), and it is a new value that holds a pointer (`text`, `int[]`, `Cursor`). The ports already treat the second kind as a normal value, for example `val status_line: text = match ...`.
2. A value that holds an alias does not say whether it can write through it.
3. Allocators cost twice: each value stores a handle, and each growing call takes one. Without arenas, the gain is only that a reader sees the allocation.
4. Resources that must be consumed carry most of the special rules.
5. The minimal alias rule is only safe on one thread.
6. The model is a borrow checker. It is simpler than Rust's, but the draft says it needs none.

The rest of this record is about points 1 and 2.

## 2. What an alias was meant to be

The original idea, in Mario's words: a way to point at a piece of memory without a copy, and without writing `place.tasks[0]` everywhere. An alias is a name for a place. It is never stored.

Steps that were agreed for this pure form:

1. The right side of `alias x = ...` must be an alias expression: a name, a field access, an index, or a call to an alias function.
2. A function can return an alias expression. The result must lie inside its parameters.
3. An alias expression can be used wherever a value is expected. A value expression cannot be used where an alias is expected.
4. `&` should only mean "this changes something". A function that only computes a location takes plain `self`, and the caller decides whether it may write there. This removes the `get` and `get_mut` twins that Rust needs. It only works while the write permission is not part of a type.

## 3. Where the pure alias breaks

An alias stays simple as long as it is never inside anything. Code wants it inside something almost at once:

- a lookup that can fail returns "an alias or an error", which is an alias inside a union,
- a record with several pieces of one buffer, such as `Request` with `method`, `path`, and `body`,
- a cursor: an alias together with a counter,
- a list of words that point into one text.

So `alias structure`, `alias union`, and the two properties in open point 20.18 are not accidents of the draft. They follow from one wish: an alias that can be combined with other data. An alias that is combined with other data is a stored pointer.

## 4. Two models

Model 1: a pointer is never stored. There are alias names, alias functions, and generators. Everything else uses indexes or copies. The model is small. It loses zero-copy records and parallel reads of one buffer. Index pairs also bring back a quiet bug: using them with the wrong buffer.

Model 2: a place can be a value. There are pointer types, and a value that holds a pointer depends on the memory it points into. This keeps zero-copy records and parallel reads. It has a long tail of consequences (section 6).

Model 1 is a subset of model 2. A mix of both, with a keyword for names and types for stored pointers, is two ways to say one thing. That mix is what felt thin from the start.

Agreed for now: continue with model 2, because zero-copy code and parallel work over shared data are goals.

## 5. Model 2 so far

Each owner type has a type that only points:

| Owns | Points |
|---|---|
| `String` | `text` |
| `List<T>` | `[]T` |
| `Heap<T>` | `*T` |

Agreed:

1. There is no `alias` keyword. A pointer is a value with a type.
2. All type signs are on the left, so a type reads in order and mirrors the expression that creates it:

   | Meaning | Type | Taking one |
   |---|---|---|
   | read pointer | `*Task` | `*tasks[0]` |
   | write pointer | `&Task` | `&tasks[0]` |
   | read slice | `[]Task` | `tasks[0..2]` |
   | write slice | `&[]Task` | `&tasks[0..2]` |
   | fixed array | `[3]int` | |
   | optional | `?Task` | |

   This reverses D8 of `decision-record.md`. D8 moved the signs to the right only because no pointer appeared in a type.
3. Parameters:

   ```matcha
   item read(x: Task): unit = ...;      // reads
   item change(x: &Task): unit = ...;   // writes, called with `change(&task)`
   item keep(^x: Task): unit = ...;     // owns, called with `keep(^task)`
   ```

   `&` is part of the type, because a write pointer is a different kind of value. `^` is on the name, because an owned `Task` is still a `Task`.
4. `val task = tasks[0]` is a copy for a plain type and an error for an owning type. It is never a move, because a move would leave a hole. Only a whole local owner moves.
5. `text` has no write form. Writing goes through `&String` or `&[]byte`, so that text stays valid UTF-8.
6. A method call takes the pointer that `self` asks for, without a sign. `board.&.task(3)` is noted as a possible explicit spelling.

Suggested, not agreed:

1. A plain parameter `x: Task` is like a local `val`: no pointer to it can leave the function. So the compiler may pass a copy or a pointer, and the program cannot tell.
2. Fields work through a pointer without a deref. For the whole target, the type on the right decides: `task = Task { ... }` writes through, and `task = &tasks[1]` points the var somewhere else.

Deferred: a third sign for "the same permission as the argument", so that one function serves read and write callers:

```matcha
item task(self: ~Board, index: int): ~Task = ~self.tasks[index];
```

## 6. The tail of model 2

The compiler must know what a stored pointer points into, also across a call. At a call it only sees the signature. A function that gets a pointer can keep it in two places: in its result, or in something it reaches through a `&` argument. There is no third place, because functions cannot use top-level vars (open point 20.10).

Four ways to give the compiler that knowledge were discussed:

| Approach | New syntax | What it gives up |
|---|---|---|
| Coarse rule: each `&` argument and the result may hold each pointer argument | none | It blocks too much, and it gets worse with each parameter. |
| `^` on a pointer parameter means "this pointer is kept" | none | `^` no longer means only "move". It says which pointer is kept, but not where. |
| `from` on the result or on a `&` parameter, written or inferred | a little | Written, it is ugly, as in `from x, y`. Inferred, the signature no longer tells everything, and a change in a body can break a caller elsewhere. |
| Lifetime parameters, as in Rust | a lot | Simplicity. Each type that holds a pointer gets a parameter. |

Mario's positions: `from` is too ugly, `^` should keep meaning "move", and lifetimes are what the design wanted to avoid.

An argument for `^` that does not depend on wording: `append(self: &List<T>, ^element: T)` with `T = text` keeps a pointer through a `^` parameter, and nobody wrote a new rule for it. So either `^` covers kept pointers, or a pointer type cannot be an element type.

Open: which of the four approaches to take.

## 7. The general finding

Precise memory safety, checked at compile time, with stored pointers, and with no cost at run time, ends in lifetimes. The information has to come from somewhere:

| Where it comes from | What you pay | Who does it |
|---|---|---|
| The programmer writes it | lifetime annotations | Rust |
| The compiler guesses safely | It blocks more than needed. | C# with `ref struct`, and the coarse rule above |
| The program checks while it runs | time and memory, and errors at run time | languages with a garbage collector or counts |
| Pointers are never stored | clumsy code and index pairs | Hylo, and model 1 |

The goals of the draft (zero-copy, parallel work, no garbage collector, errors at compile time) fix three of these four words. Precision is the one that is left to trade.

Rust has the same tree of owners. Its pointers are the same extra arrows across the tree. It differs in two places: its rule for the arrows is "many readers or one writer", and it has library types that leave the tree with a check at run time (`Rc`, `RefCell`, `Mutex`).

Three coherent places to stand:

1. Model 1: never store a pointer.
2. Model 2 with coarse rules: store pointers, write almost nothing, and accept some errors that are not deserved.
3. Model 2 with lifetimes: Rust with a different alias rule.

The systems draft tried to be in place 2 while promising the simplicity of place 1.

## 8. Tasks

The minimal alias rule says that a write in place is always safe. That is only true when one piece of code runs at a time. A task that reads a value while its parent writes it is a data race, and the rule does not catch it.

Suggested, for a design where parallel work over shared data is a goal:

1. Inside one function, the minimal alias rule holds.
2. A read pointer that is given away with `^` freezes its source: no writes at all. A write pointer that is given away locks its source: no use at all. Both last as long as the thing that received it is alive.
3. `async` takes its closure with `^`. A future holds the closure, so it depends on what the closure captured, and it must be awaited in that scope.
4. The state of a task lives on the heap, from an allocator that the call names. This answers open point 20.22.

So across tasks, the rule is the same as Rust's. The friendlier rule only holds inside one task. A separate kind of function type for tasks was rejected.

## 9. Not discussed further

These came up in the review and were left as they are:

- whether a value names its allocator once, or each growing call takes one,
- a `linear` keyword that is separate from `opaque`, and a check at run time that a list of resources is empty when it is destroyed,
- arenas, possibly as "a value made from an arena points into it".

## 10. The direction after section 6: track per place, and mark what is kept

Added on 2026-12-17, after more discussion. It answers the open point of section 6 for now.

Agreed for now:

1. The compiler tracks for each place what it points into. Types carry no parameter for it.

   ```matcha
   item Test = structure {
       firstName: text;
       secondName: text;
   };

   val a = Test { firstName = row[0..x], secondName = other_row[3..10] };
   // a.firstName blocks `row`, and a.secondName blocks `other_row`.
   ```

2. Only a function that keeps a pointer has something to say. There are two ways to keep one: return it, or store it in something that the caller passed with `&`.
3. Such a function says what the pointer points into, with an arrow from the pointer to that memory. The arrow stands after the type when the whole value points there, and in braces after the type when one field points there. It can point at a path:

   ```matcha
   item findAfter(content: text, marker: text): text -> content = ...;
   item next(self: &Mixed): text -> self.content = ...;
   item make(row: text, other: text): Test { firstName -> row, secondName -> other } = ...;

   item add(words: &List<text> -> word, word: text): unit = ...;
   item refresh(holder: &Holder { view -> holder.data }): unit = ...;
   ```

   A signature without an arrow keeps nothing. The arrow is not part of the type: it cannot stand on a field or a local.

   The type of the thing that the arrow points at decides what the arrow means. If it is an owner, such as a `String` field, the pointer points into it. If it is a pointer, such as a `text` field, the pointer points where that one points. Swift needs two words for this, `borrow` and `copy`.

   Forms that were rejected: `from` on the result, a special word `result`, an arrow on the source parameter (`content: text -> return`), a `where` clause after the signature, and an arrow in the other direction (`content -> text`). The arrow now reads as "points into", which is how the rest of the design speaks.

Suggested, not agreed:

1. The compiler infers the arrows of functions that are not exported. An exported function writes them, and the compiler checks them against the body. Then a library's signature is its full contract.
2. A way to see the two views as one: each pointer field has a hidden origin parameter. The compiler always infers it, and the path of the field is its name. The place view is the surface, and a type-based system is the engine. `arrows-and-origins.md` describes this idea in full.

Open:

1. Whether this is sound. The principle is that the list of a place may be too long but never too short. Three spots need care: a store through a pointer, chains of pointers, and things without a body such as function types and contract methods. `stored-pointers-attack.md` tries to break the rules. It finds six holes, each with a local fix, and the list of rules grows from 7 to 14.
2. A relation "the same as": when a whole value passes through a function, the lists travel with it, field by field.
3. The cost that is left: a signature with inferred arrows is not the full contract. A change in a body can break a caller elsewhere.

Checked against primary sources on 2026-12-17:

- Swift (SE-0446 and the compiler's guide for lifetime annotations): a type is marked `~Escapable` and has no lifetime parameter. The dependency is stated on the function between named parameters, for example `@lifetime(borrow a)` for the result and `@lifetime(span: copy another)` for a parameter. The compiler infers the cases without ambiguity. The types shipped in Swift 6.2, and the annotations are experimental.
- Mojo (manual, version 1.3.0): a returned reference names its origin, as in `-> ref[a, b] String` or `ref[self.names[0]]`. `Pointer` and `Span` carry an origin parameter in the type. One function can serve read and write callers, and inside it such an argument cannot be changed. The checker looks at each function body alone. The manual shows no example of a pointer stored from one argument into another.
- C#: a `ref struct` such as `Span<T>` stores a reference and has no lifetime parameter. `scoped` on a parameter means that it is not kept.

Not checked: what Hylo does, and that Rust needs `get` and `get_mut`. Sections 2, 4, and 7 say both from memory.

Changed on 2026-12-18:

- The arrow was reversed. `x -> y` now reads as "`x` points into `y`".
- The minimal alias rule was replaced by "many readers or one writer" on paths, so that one rule holds inside a task and across tasks. `arrows-and-origins.md`, section 3.5, has the rule, an example, and what it costs. Section 8 of this file describes the older plan with two rules.

## 11. Findings of the four ports

The files `*.stored-pointers.draft.mt` port the four programs to section 5 and section 10. Each file lists its rules and its own findings at the top.

1. Seven arrows in about 1,400 lines: two in the 1BRC program, two in the customer audit, none in the todo round trip, and three in the todo server. All seven are on the result.
2. No function stores a pointer into another parameter. No arrow stands on a parameter. Only a library function such as `append` on a `List<text>` would need it.
3. Seven declarations become normal: `Measurement`, `CustomerSubscription`, `Cursor`, `JsonParser`, `TodoRow`, `Request`, and `SqlParameter`. Open points 20.15 and 20.18 of the systems draft do not come up.
4. A cursor is bound with `var`, because its counter changes. The question of an alias that changes its own parts is gone.
5. Writes are more visible: `&self.stations[station_index]` shows what `alias statistics = ...` hid. A call that keeps a pointer into an owner shows it too: `findTitle(*json)`.
6. `Cursor.nextField` found a gap in the first arrow syntax: it could not say whether the result points into the argument, or into what a pointer inside the argument points into. An arrow that points at a path closes it: `text -> self.content`.
7. A result with several pointer fields can name the fields: `CustomerSubscription { customerId -> row, importedPlan -> row }`. The `plan` field holds a literal and has no arrow.
8. Two rules had to be assumed: what a `for` or `match` binding is, and how a function passes a write pointer on.
9. An error can now carry a `text` that points at a literal. That removes friction 3 of `todo-api-round-trip.draft.mt`.
