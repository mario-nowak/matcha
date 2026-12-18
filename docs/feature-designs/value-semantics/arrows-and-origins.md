---
author: claude
status: draft
---

# Arrows on the surface, origins inside

Written on 2026-12-18. This is an idea, not a decision. It describes one way to make the model with stored pointers both pleasant to read and sound to check. `stored-pointers-findings.md` has the path that led here, and `stored-pointers-attack.md` has the holes that the first set of rules had.

## 1. The idea in short

A programmer and a compiler want different things from the same fact.

The fact: `a.firstName` points into `row`, so `row` must not be freed or moved while `a.firstName` is used.

- A reader wants to see it as a relation between places, and wants declarations to stay clean.
- A compiler wants it to travel with the value through lists, generic code, and closures, with as few special rules as possible.

So the idea has two layers:

1. The surface: pointer types, and arrows in signatures. This is all that a programmer writes and reads.
2. The engine: each pointer field has a hidden origin. An origin says what the pointer may point into. It is part of the type inside the compiler, it is always inferred, and it is never written.

An arrow is then a readable way to state a relation between hidden origins.

## 2. The surface

### 2.1 Pointer types

Each owner type has a type that only points. All type signs are on the left.

| Owns | Points, read | Points, write |
|---|---|---|
| `String` | `text` | none: writing goes through `&String` |
| `List<T>` | `[]T` | `&[]T` |
| `Heap<T>` | `*T` | `&T` |

A pointer is a normal value. It is bound with `val` or `var`, and it can be a field, an element, or a result.

```matcha
val task = *tasks[0];     // *Task
val task = &tasks[0];     // &Task, and `tasks` must be a var
val name = row[0..7];     // text

item Request = structure {
    method: text;
    path: text;
    body: text;
};
```

A field of a pointer type is the visible sign that a structure points at memory it does not own. No other mark is needed on the structure.

### 2.2 Arrows

A function that only uses its pointer parameters during the call writes nothing. A function that keeps a pointer says what the pointer points into. There are two ways to keep one: return it, or store it in something that the caller passed with `&`.

An arrow goes from the pointer to the memory that it points into. Read `x -> y` as "`x` points into `y`", or as "`x` blocks `y` while `x` is used".

After a type, the whole value points there:

```matcha
item findAfter(content: text, marker: text): text -> content = ...;
item nextLine(self: &LineReader): text -> self.buffer = ...;
item nextField(self: &Cursor): text -> self.content ! RowError = ...;
```

In braces after a type, one field points there. The field is on the left, as in the literal that builds the value:

```matcha
item make(row: text, other: text): Test { firstName -> row, secondName -> other } = ...;
```

The same two forms stand on a `&` parameter that keeps a pointer:

```matcha
item add(words: &List<text> -> word, word: text): unit = ...;
item refresh(holder: &Holder { view -> holder.data }): unit = ...;
```

Rules of the surface:

1. The arrow points at a path that starts at a parameter: `content`, `self.buffer`, `self.content`.
2. The type of that path decides what the arrow means. If it is an owner, such as a `String` field, the pointer points into it. If it is a pointer, such as a `text` field, the pointer points where that one points. So "points into" is a little loose for the second case.
3. Several targets are a list: `text -> first, second`.
4. An arrow is not part of the type. It can only stand in a signature, on the result or on a `&` parameter.
5. A signature without an arrow keeps nothing. Text in static memory needs no arrow.

### 2.3 What a reader sees at a call

```matcha
val line = reader.nextLine();     // `line` points into `reader.buffer`
val field = try cursor.nextField(); // `field` points where `cursor.content` points
```

The reader looks at the signature, as for any other question about a call. The compiler names the places in each error: "`reader` cannot change here, because `line` points into `reader.buffer` and is used on line 12".

## 3. The engine

### 3.1 Origins

An origin is a set of things that a pointer may point into. A member of the set is one of these:

- a place in the current function, such as `row` or `reader.buffer`,
- an origin of a parameter, which stands for memory of the caller,
- static memory.

The set may be too large. It is never too small.

### 3.2 Hidden parameters

Inside the compiler, each pointer field of a type has one origin. The programmer writes the left column. The compiler sees the right column.

| Written | Inside the compiler |
|---|---|
| `text` | `text[o]` |
| `Test`, with two `text` fields | `Test[o1, o2]` |
| `Cursor`, with one `text` field | `Cursor[o]` |
| `List<text>` | `List<text[o]>` |
| `?Request` | `?Request[o1, o2, o3]` |
| a closure that captured a `text` | a closure type with one origin |

A type that contains itself uses the same origins at each depth. A type parameter `T` carries the origins of whatever type it stands for.

```matcha
val a = Test { firstName = row[0..x], secondName = other[3..10] };
// inside the compiler: a has the type Test[{row}, {other}]
```

The path `a.firstName` is the name of the first origin. That is why the surface can speak about places: each origin has a place that names it.

### 3.3 What the type system does for free

Because the origin is part of the type, the usual rules for types carry it:

- An assignment, a field store, and a call pass the origins along with the value.
- `words.append(word)` puts a `text[o]` into a `List<text[o']>`, so `o'` grows by `o`. No rule for "a store through a pointer" is needed.
- Generic code does not look inside `T`. The origins travel inside it.
- A closure that captured a pointer has an origin in its type. A function type that a closure is passed as has to agree with it.
- An error value is a value with a type, so its origins are checked like a result.

### 3.4 What an arrow means inside

An arrow states that the origin of its left side includes its right side.

| Arrow | Inside the compiler |
|---|---|
| `text -> content` | the origin of the result includes the origin of `content` |
| `text -> self.buffer` | the origin of the result includes the place `self.buffer` |
| `Test { firstName -> row }` | the first origin of the result includes the origin of `row` |
| `words: &List<text> -> word` | after the call, the origin of the elements of `words` includes the origin of `word` |

A signature without an arrow states that no such relation exists. The body is checked against its signature: a function that returns or stores a pointer without the arrow for it is an error.

### 3.5 What the type system does not do

Origins only say what a pointer may point into. A second check uses them:

1. Many readers or one writer. Two paths overlap when one is the start of the other, and `[_]` matches each index. While a write pointer to a path is used, nothing else may read or write a path that overlaps it. While a read pointer to a path is used, nothing may write a path that overlaps it.
2. An owner cannot move or end while it is in an origin of a value that is used later.
3. A value that is used later keeps everything in use that it can reach.
4. The end of a scope is checked step by step. A `defer` and a written destroy method are uses.

Rule 1 was chosen on 2026-12-18. It replaces the minimal alias rule of the systems draft, which allowed a write in place while other pointers were used. That rule is only safe on one thread: a write is often several steps, and another thread that reads between them sees half of it. With rule 1, the same rule holds inside one task and across tasks.

An example. `someUser` is a `&User` that points at `user1.friends[_].friends[_]`:

| Path | Overlaps | While `someUser` is used |
|---|---|---|
| `user1`, `user1.friends`, `user1.friends[_]`, `user1.friends[_].friends`, each as a whole | yes, each is the start of the path | blocked |
| `user1.friends[_].friends[_].name` | yes, it lies below the path | blocked |
| `user1.name` | no | free |
| `user1.friends[_].name` | no, it branches off at `name` | free |

What rule 1 costs: two nested loops over one list cannot both write, two pointers into one list cannot both write, and the hash table of the 1BRC port cannot write the union that it matches on.

What rule 1 removes: holes 2.4, 2.5, and 2.6 of `stored-pointers-attack.md` are errors under it, so R11, R12, and R13 of that file are not needed as rules of their own. `text` needs no special rule, because a read pointer already stops each write below it.

Rules 2 to 4 are R4, R10, and a part of R11 of `stored-pointers-attack.md`. I believe the other rules of that list follow from section 3.3: R2, R7, R8, R9, and R14. That is a belief and not a result.

## 4. Three rules that keep the two layers one

A reader must never have to know that the engine exists. Three rules protect that.

1. The compiler never speaks about origins. Each message names places: "`a.firstName` points into `row`".
2. Everything that the engine relies on at a function boundary can be written with arrows. If a relation cannot be written, the engine may not use it across a call.
3. A pointer is always visible in a type. `firstName: text` shows that the structure points at memory it does not own.

Rule 3 answers a known problem. Rust can leave out a lifetime parameter, and it has a lint against that, because "elided lifetime parameters can make it difficult to see at a glance that borrowing is occurring" (rustc lint `elided_lifetimes_in_paths`). Here the borrowing shows in the field types.

Rule 2 is not met yet. See section 5.

## 5. Open points

1. Things that the engine has and the surface cannot write yet:
   - the origin of the elements of a slice or a list. `stored-pointers-attack.md` writes `?text -> words[_]`, and that spelling is a placeholder.
   - a function type whose closure keeps its argument. It has no syntax. A placeholder word `keeps` stands in for it.
2. Whether the hidden origins can always be inferred without help. Inside one function body I expect so. Across functions it depends on point 3.
3. Whether arrows are written or inferred. One suggestion: the compiler infers them for functions that are not exported, and an exported function writes them. Then a library's signature is its full contract, and a change in a body cannot break a caller in another library.
4. One function for read and write callers. Today a type needs two functions, such as `task` and `editTask`. Mojo has one, and inside such a function the argument cannot be changed.
5. When a value ends. The systems draft ends an owner at the end of its scope. Mojo ends a value after its last use and keeps it alive while a reference to it is used. That may remove some errors and make rule 4 of section 3.5 simpler. It was not looked at.
6. Tasks. Rule 1 of section 3.5 holds across tasks, so no second rule is needed for pointers. Still open: how a task is started and awaited, and where its state lives.
   Closures are open too. A closure that captured `&total` is like a structure with a `&int` field, and needs no mark on its type. A closure that owns what it changes needs write access to itself to be called. The systems draft marks both cases with `&` on the function type, and that reads like a write pointer to a closure.
7. Soundness. Nothing here is proven or run. The first set of rules had six holes in one pass. Before this is built, the rules should be written as a small formal model and tested with generated programs.
8. I know of no language that ships exactly this combination.

## 6. How it relates to other languages

These points were checked against primary sources on 2026-12-17 and 2026-12-18.

| | Where the dependency lives | What is written |
|---|---|---|
| Rust | in the type, as a lifetime parameter | `Holder<'a>`, and `'a` in signatures |
| Mojo | in the type, as an origin parameter | `Pointer[T, origin]`, and `-> ref[self.names[0]] String` on a result |
| Swift | on the function, between named parameters | `~Escapable` on the type, and `@lifetime(borrow a)` or `@lifetime(span: copy another)` |
| This idea | in the type inside the compiler, on the function for the reader | pointer types, and arrows |

- Mojo's result form names a variable or a path, as the right side of an arrow does. Its `Pointer` and `Span` types carry an origin parameter that the programmer declares. Its manual says that origins are handled by the compiler most of the time, and that the checker looks at each function body alone.
- Swift's types only say yes or no, and the dependency is stated on the function. Its two words `borrow` and `copy` are the two meanings that the type of the path decides here. The annotations are experimental.
- Rust is the only one of the three whose system is known to be complete in practice. Its rule for pointers is the same as rule 1 of section 3.5. Inside one function it also thinks in paths: it knows "that it's possible to borrow disjoint fields of a struct simultaneously", and it treats each index of an array as the same place (Rustonomicon, "Splitting Borrows"). Across a call it loses the path: a method takes all of `self`, and a signature cannot name a field. A fix called view types was sketched in 2021 and has not shipped (Niko Matsakis, "View types for Rust").

## 7. What this could contribute

One sentence: lifetimes on function signatures that are easier to read and a little more exact, and that do not spread into the declarations of types.

1. Readable. An arrow names places: `text -> self.buffer`. Rust writes `fn next_line<'a>(&'a mut self) -> &'a str`.
2. A little more exact. The path survives the call. After `val line = reader.nextLine()`, only `reader.buffer` is blocked, and the other fields of `reader` stay usable. The field form says which field of a result points where.
3. It does not spread into the source code. A structure with three `text` fields has no parameter, and nothing that contains it has one. Inside the compiler, the origins may still be carried by types.

Each piece has a relative:

| Piece | Who else has it |
|---|---|
| naming a place, not a lifetime | Mojo, in results |
| no parameter on types | Swift, experimental |
| a path that is kept through a signature | sketched for Rust, not shipped |
| the field form `Test { firstName -> row }` | none of the languages that were checked |

So the contribution would be the combination, with one syntax for all of it. Only Rust, Mojo, Swift, and C# were checked.

One limit: this covers what is blocked after a call. During the call, a method with `self: &LineReader` still gets the whole reader. A method that takes only a part of `self` is a further step that is not designed.

The claim is on paper. It becomes a contribution when a checker exists and the rules have been tested.

## 8. What speaks against it

1. Two layers can drift apart. Each feature that the engine gets and the surface does not is a place where a user sees an error that nothing they can write will fix.
2. The engine is as much work as Mojo's or Rust's, and the translation of each error back to places comes on top.
3. With inferred arrows, a signature does not tell everything.
4. The surface is new. A reader may take `text -> content` for a function type, or take the arrow for a part of the type.
