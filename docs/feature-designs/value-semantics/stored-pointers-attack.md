---
author: claude
status: draft
---

# Stored pointers: an attempt to break the rules

Written on 2026-12-17. `stored-pointers-findings.md`, section 10, describes a model where the compiler tracks for each place what it points into. This file writes the rules of that model down and then tries to find programs that the rules accept but that are not safe.

Nothing here was run. Each attack is a program on paper and an argument. "Holds" means that I found no way through, not that it is proven.

## Result in short

1. The first list of rules (section 1) is not sound. Six attacks get through.
2. Each of the six has a local fix: one more rule. No attack needs a lifetime parameter on a type.
3. The list grows from 7 rules to 14. Each rule is a place where a mistake in the compiler is a memory error.
4. Three fixes change how the language feels: function types need arrows, `text` can only point into text, and a type with its own destroy method needs a check of its own.
5. Tasks stay unsafe under these rules. That was known (open point 20.21 of the systems draft).

## 1. The rules as they stood

These are the rules that the discussion and the four ports used.

- R1. Each place that holds a pointer has a list of the memory that it may point into. The list may be too long. It is never too short.
- R2. An assignment to a whole local replaces its list. Each other store adds to a list: through an index, a field of an element, or a pointer.
- R3. While a pointer is used later, no write may free, move, or change the type of memory in its list. A write to a place is such a write when a heap buffer or a union payload lies between that place and the memory. Passing a place with `&`, and calling a method that takes `self` with `&`, count as such a write to the whole place. A write of bytes in place is allowed.
- R4. An owner cannot move, and cannot reach the end of its scope, while a pointer into it is used later.
- R5. In one call, a place passed with `&` must not overlap another argument.
- R6. A function may return a pointer, or store one through a parameter, only if its signature has an arrow from that target to the memory that the pointer points into. The body is checked against its arrows. Text in static memory needs no arrow.
- R7. After a call, the left side of each arrow gets the lists of its right side.

## 2. Attacks that get through

### 2.1 A closure keeps its argument

```matcha
item forEachLine(content: text, action: &(text) => unit): unit = ...;

var words: List<text> = [];
{
    val content = try readAll(path, pool);
    forEachLine(content, [&words] (line) => { try words.append(line, pool); });
}                    // `content` is freed here
print(words[0]);     // reads freed memory
```

`forEachLine` has no arrow, so R7 adds nothing to `words`. The closure body stores `line` into `words`, but the function type `&(text) => unit` does not say so. The pointer leaves through the closure.

Fix, R8: a function type carries arrows too. A closure only fits a function type when it keeps no more than the type allows. A parameter of a function type is a target like a `&` parameter:

```matcha
item forEachLine(content: text, action: &(keeps text) => unit -> content): unit = ...;
```

The arrow says that the closure may point into `content`. The word `keeps` says that the closure may keep its argument in what it captured. `keeps` is a placeholder: function types have no syntax for this yet. The cost is real: code that passes functions around gets arrows.

### 2.2 A function points a value into itself

```matcha
item Holder = owning structure {
    data: String;
    view: text;
};

item refresh(holder: &Holder): unit = {
    holder.view = holder.data[0..3];
};

refresh(&holder);
try holder.data.append("more", pool);   // can move the buffer
print(holder.view);                     // reads freed memory
```

`refresh` has one parameter, so no arrow seemed necessary. After the call, the caller does not know that `holder.view` points into `holder.data`.

Fix, R9: both ends of an arrow can be in the same parameter. R6 already demands it when read strictly, and the rule must say so: `holder: &Holder { view -> holder.data }`. After such a call, each pointer place in `holder` may point into everything that `holder` owns.

### 2.3 A defer or a destroy method reads a pointer too late

```matcha
var log = Log.open(output);          // holds `line: text`
val message = try String("done", pool);
log.line = message;
defer log.flush(io);                 // reads `log.line` when the scope ends
```

Locals are destroyed in reverse order. If `message` is destroyed before the `defer` runs, `flush` reads freed memory. The same happens without a `defer` when a type has its own destroy method that reads a pointer field.

Fix, R10: the end of a scope is a sequence of steps, and each step is checked like normal code. A `defer` body is a use at the point where it runs. A destroy method that the type wrote itself counts as a use of each pointer field of the value. A generated destroy never follows a pointer, so it counts as no use. Rust has the same problem and calls its rule the drop check.

### 2.4 A place is read through a pointer after its list changed

```matcha
var a = Test { firstName = title[0..2], secondName = title[2..4] };
val p = *a;
{
    val temporary = try String("abc", pool);
    a.firstName = temporary[0..1];
}                        // `temporary` is freed here
print(p.firstName);      // reads freed memory
```

R3 allows the write to `a.firstName`, because it is a write in place. `a.firstName` itself is not named again, so it looks unused. But `p` still reads it.

Fix, R11: a place is in use as long as a pointer that is used later can reach it. So `p` keeps all of `a` in use, and the end of the inner scope is an error by R4.

### 2.5 Two arguments that overlap through a stored pointer

```matcha
item fill(request: &Request, buffer: &String): unit ! OutOfMemory = {
    try buffer.append("more", pool);   // can move the buffer
    print(request.path);               // `request.path` pointed into it
};

try fill(&request, &buffer);
```

R5 compares the arguments as places. `request` and `buffer` are different places, so the call passes. But `request.path` points into `buffer`.

The same happens with a write pointer inside a plain argument: `change(holder)` can write the caller's data through `holder.target: &Point`, with no `&` at the call.

Fix, R12: the overlap rule uses the lists. An argument passed with `&` must not be in the list of any pointer place that another argument can reach. A write pointer inside an argument counts as passing its target with `&`.

### 2.6 A text over bytes that change

```matcha
var bytes: List<byte> = ...;
val name = try text.fromBytes(bytes[0..4]);   // checks UTF-8 once, no copy
bytes[0] = 255;                               // a write in place: allowed by R3
print(name);                                  // not valid UTF-8 anymore
```

R3 rests on the idea that a write in place is always safe. That is not true for a pointer whose type promises something about the bytes. If any code trusts that promise, for example to skip a bounds check while decoding, this is a memory error.

Fix, R13: a `text` only points into a `String`, another `text`, or static memory. The bytes of a `String` change only through its own methods, and those take `&`, so R3 stops them. Making a `text` from a `[]byte` copies the bytes. A view with a promise over memory that others can write would need a stronger lock, and the model has none on one thread.

## 3. Attacks that need a rule to be said clearly

These do not break the idea. They break a short version of a rule.

### 3.1 An error value carries a pointer

```matcha
item parse(input: text): Json ! JsonError = ...;   // JsonError holds `near: text`

item load(path: text, system: System): Config ! JsonError = {
    val content = try system.io.readFile(path, system.allocator);
    val json = try parse(content);   // an error leaves with a pointer into `content`
    ...
};
```

R14: an arrow on the result covers the error value as well. A `try` returns from the function, so the error is checked like a returned value. Here `parse` needs `Json -> input ! JsonError`, and `load` is rejected, because `content` is a local.

### 3.2 Arrows on `^` parameters and on generic parameters

```matcha
item wrap<T>(^value: T): Box<T> = ...;
```

With `T = text`, the pointer in `value` ends up in the result. So an arrow can stand on a parameter of each mode, and generic code must treat `T` as a type that may hold a pointer. `append` becomes `self: &List<T> -> element`. This is part of R6.

### 3.3 Into the argument, or where the argument points

The audit port found this. R7 must take both when the types allow both: the result may point into what the argument owns, and into what the pointers inside the argument point into. A plain parameter can only be the second case, because a pointer into it could point at a copy. An arrow that points at a path makes it exact: `text -> self.content`. The type of the field decides the meaning: for an owner, the result points into it, and for a pointer, the result points where it points.

## 4. Attacks that the rules hold against

| Attack | Why it fails |
|---|---|
| Store a pointer through a pointer: `val p = &words; p.append(row[0..2])` | R2 adds to the list of each place that `p` may point at. |
| Return a structure that owns a `String` and holds a slice of it | The slice points into a local, so R6 rejects the return. R4 rejects the move. |
| Change the case of a union through a second pointer while a pointer into its payload is used | A write through a pointer is judged at its targets, so R3 applies. |
| Call `reader.hasNextLine()` while a line from `nextLine()` is used | The call passes the reader with `&`, and the line points into its buffer. R3. |
| Shrink a list while a slice of it is used | Each method that can shrink takes `&`. R3. |
| Replace an element while a slice of its `String` is used | The buffer of the string lies between the element and the slice. R3. |
| Keep a pointer from one loop step in an outer list | The local of the step ends while the list is used. R4. |
| `words.appendAll(words[0..2])` | The argument overlaps `self`. R5. |
| Move a value that points into itself | A pointer into it is in use. R4. Such a value can never move or be returned. |

One limit belongs here. A library type behind a handle, such as `Database`, can store a pointer in memory that the program never sees. The checker cannot see that. The unsafe layer must follow its own arrows.

## 5. A harder program

The four ports only use slices over one buffer for a short time. This program fills a list of slices, sorts it, and returns it.

```matcha
// The result holds slices of `content`, so `content` is blocked while the result is used.
item splitWords(content: text, allocator: Allocator): List<text> -> content ! OutOfMemory = {
    var words: List<text> = [];
    var start = 0;
    var index = 0;
    while index <= content.length : index += 1 {
        if index == content.length or content.getByteAt(index) == ' ' {
            if index > start {
                try words.append(content[start..index], allocator);   // `append` is `self: &List<T> -> element`
            }
            start = index + 1;
        }
    }

    return words;
};

item sortByLength(words: &List<text>): unit = {
    var index = 1;
    while index < words.length : index += 1 {
        var position = index;
        while position > 0 and words[position - 1].length > words[position].length {
            words.swap(position - 1, position);
            position -= 1;
        }
    }
};

// Returns one of the slices. It comes out of the list, and the list got it from somewhere else.
item longest(words: []text): ?text -> words[_] = {
    var best: ?text = none;
    for word in words {
        best = match best {
            none => .Some(word),
            .Some(current) => if word.length > current.length { .Some(word) } else { .Some(current) },
        };
    }

    return best;
};

item report(path: text, system: System): unit ! ReportError = {
    val content = try system.io.readFile(path, system.allocator) as .Read;
    var words = try splitWords(content, system.allocator);
    sortByLength(&words);
    val best = longest(words);
    // try content.append("x", system.allocator);   // error: `words` and `best` point into `content`
    match best {
        none => system.io.output().write("empty\n"),
        .Some(word) => system.io.output().write(word),
    };
};
```

What it shows:

1. It works, and it reads like normal code. `List<text>` and `?text` need nothing special.
2. Three functions, two arrows. `sortByLength` needs none, because `swap` moves pointers inside one list.
3. `longest` is the case of section 3.3. Its result does not point into the slice `words`. It points where the elements of `words` point, so the arrow points at the elements: `?text -> words[_]`. Then `best` blocks `content`, and `words` itself can still change. The spelling `[_]` for "each element" is a placeholder.
4. A sort with a comparison function, `sortBy(&words, (a, b) => a.length < b.length)`, is fine with R8: the closure keeps nothing.
5. Returning `words` from `report` is an error, because `content` is a local. To return it, `report` would return `content` and the list together, and that is the value that points into itself from section 4. It cannot move. So "read a file and return slices of it" needs the caller to own the content, or the function must return indexes or copies. Rust has the same limit.

## 6. The rules after the attempt

R1 to R7 as in section 1, with R6 read as in 3.2 and R7 as in 3.3. In addition:

- R8. A function type carries arrows. A closure must fit them.
- R9. An arrow can go from a parameter to itself.
- R10. The end of a scope is checked step by step. A `defer` and a written destroy method are uses.
- R11. A pointer that is used later keeps everything in use that it can reach.
- R12. The overlap rule uses the lists, and a write pointer inside an argument counts as `&`.
- R13. A `text` only points into text.
- R14. An error value is checked like a result.

## 7. What I conclude

1. The idea survives. Each hole closes with a rule about places and lists. None needs a parameter on a type.
2. The model is not small. Fourteen rules are more than "one rule and a list for each place". The first description was too kind.
3. R8 is the one that costs the most in daily code. Each function that takes a function and passes it a pointer needs a decision about arrows.
4. R13 means that the idea "a write in place is always safe" has an exception. There may be more types like `text`. Each type with a promise about its bytes needs a look.
5. R10 and R11 are easy to state and easy to get wrong in a compiler.
6. Tasks are not covered. A task that reads through a pointer while its parent writes in place is a data race under R3. The freeze rule of `stored-pointers-findings.md`, section 8, is still needed.
7. I found these six holes in one pass. I would expect a second pass by someone else to find more. Before building this, the rules should be written as a small formal model and tested with generated programs.
