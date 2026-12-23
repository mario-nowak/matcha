# The path model

Status: draft of 2026-12-23. It covers the whole language of the prototype. The checker in `experiments/reference-checker/src/` implements it.

This is the short model. It replaces the exemptions of `core-model.md` (section 2.3 there) with a simpler idea: **a reference locks its target under every name that reaches the target.**

## 1. Locks

A borrow makes a reference. The reference locks its target while it is in use.

```matcha
var x = 1;
val w = &x;      // locks `x`
val h = &w.*;    // locks `w.*` and `x`, which are two names of the same place
h.* = 2;
```

1. The names of the target are the path that the code wrote, and the names that each reference on the way has for its own target.
2. `h.* = 2` needs no exemption: no lock is on the path `h.*`.
3. `w.* = 2` and `x = 2` conflict with `h`. The checker sees that from the paths alone.
4. A reference locks only its own target. After `val held = &keeper.*.count;`, only `count` is locked. The rest is locked only while `keeper` itself is in use.

A name can become outdated:

1. A new value for `w` ends the locks on paths that go through `w`, such as `w.*`. The path `w` itself still names the same place.
2. So after `w = &y;`, `h` still locks `x`, but no longer `w.*`.
3. A reference in `w` does not lock a path that goes through `w`. That path would lead through the reference itself.

## 2. Basic operations

The checker translates each statement into these operations:

| Operation | Meaning |
|---|---|
| `borrow` | makes a reference |
| `copy` | copies a value, with the references in it |
| `move` | takes a value out of a name |
| `store` | puts a value into a place |
| `take` | takes a value out of a place that gets a new one (`replace`), or out of a list that a loop empties (`drain`) |
| `end` | ends the names of a block |
| `bundle` | puts several references into one closure |
| `call` | gives new references to a result, and to places behind the arguments |
| `create` | a call of a trusted function: puts a value into a new place of an owner, and makes a reference to the place |
| `make` | finishes a new value that may own memory or a file |
| `release` | frees or closes a value |
| `attempt` | the call before may have failed, and then the function leaves through an error |
| `leave` | returns from a function body |

## 3. What the checker knows

At each point the checker knows four things. Each one is a possible fact, so where paths meet, it takes the union. No fact is a guarantee, so a merge cannot get one wrong.

1. For each reference: where it may point, and which locks it has.
2. Which locks are up to date. Two borrows of the same path are two locks, because only one of them may be outdated.
3. Which names may have been moved.
4. Which names and temporaries may hold a value that must still be released.

## 4. In use

A reference is in use if a later operation may read it before it gets a new value.

1. To follow, copy, move or borrow a reference is to read it.
2. A reference in use keeps every reference in use that it can reach.
3. A value on its way into a place is in use until the store. An argument is in use until the call.
4. When a function returns, everything behind its parameters is in use, because the caller may read it.

## 5. The general rules

| Rule | Text |
|---|---|
| L1 exclusive writer | While a write lock counts, no other path reads or writes the locked place. |
| L2 stable reader | While a read lock counts, nothing writes the locked place. |
| L3 no dangling | A name cannot end while a lock on it counts. |
| L4 write permission | A write needs a `var`, or write references only on its path. |
| L5 one owner | A moved name cannot be used until it gets a new value. Only a whole name can be moved. |
| L6 honest signature | When a function returns, every reference that the caller can see points where the signature says, and none is a second way that the signature hides. |
| L7 nothing forgotten | A value that must be released cannot end, and an assignment cannot drop it. |

An operation touches a locked place in two cases:

1. The locked path is the start of the path that the operation uses.
2. The path that the operation uses is the start of the locked path. A store and the end of a name do not touch what is behind a reference. A copy, a move and a borrow do, because the new value gives access to it.

**Nobody can write through a read reference.** So a write that gets to the locked place only through a read reference counts as a read:

```matcha
val first = *parser.tokens[0];    // `parser.tokens` is a read slice
advance(&parser);                 // may replace `parser.tokens`, but cannot change an element behind it
val v = first.*;
```

The element stays safe, because `first` also locks it under the name of its owner.

## 6. Calls

### The notation

There are two signs, and each one has one meaning:

1. **`->` says where a reference points.** It stands after the reference: `*int -> source`.
2. **`[...]` gives a type the places that it needs inside:** `View[source]`.

A place is a name or a path:

```matcha
item View[place] = structure { target: *int -> place; };

item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };
item show[place](view: &View[place], value: *int -> place): unit = { view.*.target = value; };
item remember(arena: *Arena, value: *int): *Link[value.*] -> new arena.* = { return create(*arena.*, Link { target = value }); };
```

1. **A type** declares a name for the places of its references. Every reference in it needs one. Types that contain each other share all their names, such as `Node[names, comments]` and `Next[names, comments]`.
2. **A function** can declare names too. References with the same name may point into the same places.
3. **A parameter** can only use names. It can also leave them out. Then each reference, and each place in the brackets of its type, has a place of its own that nobody can name.
4. **A result** can use names and paths. A path starts at a parameter. A result must say everything, except behind a reference to a place that the caller already has.
5. A reference to a reference needs parentheses: `&(*int -> numbers) -> slots`. The last arrow belongs to the outer reference.

### What a call does

A call needs no rule of its own. **A result is a borrow through the argument.**

```matcha
val held = countOf(&depot);      // like `val held = &depot.count;`
```

1. The call puts each argument into a temporary, such as `%1 = &depot`.
2. The result is a borrow of `%1.*.count`. Its names include `depot.count`, by section 1.
3. **A name stands for every place that a reference with this name in the arguments points at.** So a result with the name `source` is a borrow of one of these places.
4. With several places, the result may be any of these borrows.
5. If a place is larger than the result type, the result may be each part of the place that has the type.

**Inside one name, a function can move references around.** It can also narrow a reference to a part of its target. So after the call, each reference that the function can change may be any other one with the same name, or a part of it:

```matcha
var view = View { target = *a };
show(&view, *b);                 // now `view.target` points to `a` or to `b`
```

1. The function can change what it reaches through write references, at any depth. The caller does not know what it did, so the old target stays possible.
2. The moved reference keeps its locks. The place that it came from is not locked.
3. A value of type `T` brings its references along. So `T` works like a name. See section 10.

**The function cannot make a second way to a place that the caller can still write.** This is what makes a call harmless for two write references with the same name:

```matcha
item Pair[numbers] = moving structure { left: &int -> numbers; right: &int -> numbers; };
item link(pair: &Pair): unit = { pair.*.left = &pair.*.right.*; };    // Rejected
```

The caller may count on the opposite: `left` and `right` may have traded places, but they still point at two places.

### How a body is checked

A function body is checked once:

1. At the start, each reference that a parameter reaches points at its own unknown place in the caller.
2. These places belong to the caller. So they stay when the function overwrites, moves or ends the reference that led to them. After `a.*.near.*.data = b; a.*.near = c;`, the caller must still hear about `b`.
3. At each return, L6 compares the references with the signature. Each one must point into the places of its name.
4. **The names hold at any depth.** So a new node that the function hangs into a chain must fit the names of the chain, and so must every reference in it.
5. A reference to a place that the caller can still write must be a result, or come from an argument that the function has consumed. Otherwise it is a second way.
6. A body cannot hand out a writer and another reference to the same place. L1 and L2 reject it by rule 4 of section 4. A call relies on that.

## 7. Boxes and lists

They need no general rule of their own.

1. The value in a box is an inner part of the box, like a field. `b.*` is the path `b.box`.
2. All elements of a list are one place, `values._`. The checker cannot tell indexes apart.
3. A slice is a reference to that place. `items(values)` is a borrow of `values._`, and `slice[0]` is the path `slice.[_]`, which means "some element".
4. `append` is a store into `values._`. So it conflicts with every reference to an element.
5. A `for` loop keeps the slice in a hidden name. Each iteration borrows `hidden.[_]`.

A path with an element step does not name one place for sure. Three things follow:

1. A store into an element keeps the old references too, because they may be in another element.
2. It does not make other names outdated.
3. A reference in an element does lock paths through the elements. After `slice[1] = &slice[0].*;`, every later use of `slice[0].*` conflicts, because the list may hold two references to one place.

The third point is why L6 speaks about references that the caller **already had**. A function may move the caller's references around in a list. It may not make a new writer from one of them, because the caller would not know about the link.

## 8. Unions and recursive types

A union needs no rule of its own. Each case is an inner part of the union, like a field. `match` borrows the part of each case, and every arm counts as possible.

A recursive type is harder, because its paths never end: `tree.left.left.left`. So the checker keeps the first step into the type, and folds everything behind it:

| Fold | Meaning |
|---|---|
| `pair.right.~Tree` | some `Tree` deeper inside `pair.right`, through one step or many |
| `node.next.~*Node` | some `Node` further on, behind at least one reference |

So the two sides of a fork stay apart, also after a call:

```matcha
val right = rightOf(*pair);     // the result is `*Tree -> fork.*.right`
pair.left = Tree.Leaf(0);       // allowed: `right` is `pair.right`
val seen = right;
```

1. A fold does not name one place for sure. So the three points about elements in section 7 hold for folds too.
2. A lock with a fold touches every place that the fold may stand for.
3. `node.next.~*Node` counts as behind a read reference only if every reference that `node` can lead to is a read reference.
4. A place such as `fork.*.right` covers the place itself and everything folded inside it.
5. The path that the code writes is never folded. So `left` and `right` of one fork can be borrowed at the same time.

A call needs care, because a function sees less than its caller. The caller may know three nodes as `one`, `two` and `three`. In the function, all nodes after the first one are the same fold.

1. A path counts in its folded form, for the function and for the caller. So `-> first.*.next.More.*` means any node after the first one.
2. All references in one fold have the same name. So the function may move a reference from `three` to `two`, by section 6.

## 9. Closures

**A closure is a bundle of references, one for each place that it captures.** `[^name]` moves a value in instead, with the references in it.

1. Making a closure borrows each captured place, as `&place` or `*place`. So the closure locks these places while it is in use.
2. A call of a closure is a call with the closure as a hidden argument: `&action` if it writes, and `*action` otherwise.
3. A closure writes if its body writes a captured place or a value that was moved in. After `[^w] () => { w.* = 1; }`, each call is a write.
4. The body is checked like a function body. The captured names stand for places of the caller. The type of a closure names no places, so the body cannot change where a captured reference points.

The type `() => *int` does not show what the closure holds. So the checker needs two more steps for paths:

| Step | Meaning |
|---|---|
| `action.?` | any place that the closure captured |
| `action.^own` | the values that were moved into the closure |

1. The result of a call may point at every place of its type that the closure reaches, and into `action.^own`. So `action` stays locked while the result is in use.
2. The place `action.*.*` means everything behind the closure. The place `action.*` also covers the values that it owns.
3. A function that returns a closure hands out everything that the closure holds. The arrow on a closure type says where its captures point: `() => int -> held`.

## 10. Generic functions

**In the body, a value of `T` is like a closure: it may hold references that nobody can see.** So `given.?` stands for any place that a value `given: T` points at.

**At the call, a value of `T` is handed on as it is.** The body cannot look into a `T`. It can only move or copy the whole value. So each reference in the result was at the same position in the argument, and it keeps its locks.

```matcha
item copy<T: Copyable>(given: *T): T = { return given.*; };
val other = copy(*pair);     // `other.f` is `pair.f`, and `other.g` is `pair.g`
```

1. The body is checked once, with `T` unknown.
2. **`T` works like a name for the places of its references.** So a `T` in the result needs no arrow. It may be any `T` that the function got, or one that a closure among the arguments gave back.
3. A call uses the type that it gives `T`. If `T` is a structure with two references, each of them keeps its own locks.
4. A result of a type that is not `T`, such as `*T`, follows the normal rules of section 6.

## 11. Frees, files and errors

**A value that must be released is a debt of the name that holds it.** That is an open file, and with `explicit frees;` also a value that owns memory.

1. A new value puts the debt on its temporary. A store, a move or a call hands the debt on with the value.
2. `free`, `close` and a `^` argument pay it.
3. At the end of a name, there must be no debt on any path (L7).
4. An assignment cannot drop a value with a debt. `replace` gives the old value back instead.

An exit is `return`, `fail`, or a `try` whose call fails. It leaves every block, from the inner one to the outer one. In each block, the deferred statements run first, in reverse order. Then the names end. So L3, L6 and L7 apply to every exit without a rule of their own.

A failing `try` can stop a statement in the middle:

```matcha
val pair = join(Box(1), try mayBox());    // Rejected: who frees the first box?
```

The first box is only in a temporary. The error ends the temporary, so L7 rejects the program. The way out is a name with an `errdefer`.

A `drain` loop frees the list itself. The elements that it did not reach are still a debt, so an exit out of the loop needs elements that own nothing.

## 12. New places

Some values own memory that their type does not show. An arena is the best-known example. The model has no rule for arenas. It has a rule for **functions that make new places**.

```matcha
item Arena = moving structure { size: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
```

`-> new arena.*` says two things about the result:

1. **The place belongs to `arena`.** It is an inner part of `arena`, like a field. So a reference to it locks `arena` against a free, a move and a write.
2. **The place is new, and nobody else can reach it.** No path leads from `arena` to it. So a read of `arena` does not touch it, and two calls never give the same place.

**The checker cannot prove the second point.** The function that hands out the memory has to promise it. That is the meaning of `trusted`. A trusted function has no body that the checker sees. It takes the owner and one value, and it gives back a reference to the new place that holds this value. The value must own nothing, because the owner frees its memory without looking inside.

A normal function can also have a `new` place in its result. The checker checks it like every other place: the result must come from a call with a `new` place of the same owner. It is not possible to give back an older place, because no path leads to one.

The caller does not see what a normal function stored in its new places. **So the brackets must say it:** `*Link[value.*] -> new arena.*`. If nodes in the arena point at each other, that is a place too: `*Node[new arena.*, source] -> new arena.*`.

A name can also stand for an owner. Then a reference with this name may point at an old place or at a new one:

```matcha
item simplify[nodes, source](tree: *Tree[nodes, source] -> nodes, arena: *Arena -> nodes): *Tree[nodes, source] -> nodes
```

## 13. Known strictness

1. A reference that is copied, moved or borrowed counts as read, also if nothing follows it later.
2. After `pair.g = &pair.f.*;`, the whole `pair` cannot be moved while `g` is in use. The lock is on `pair.f.*`, and a move would change that path.
3. After `slice[0] = &slice[0].*;`, the list counts as linked, although the new reference replaces its own source.
4. A store through a reference, such as `slot.* = other;`, does not end the use of the old value. So the old value still counts as in use before the store.
5. L7 looks at the type of a union, not at the active case.
6. Two results of a closure that creates cells count as the same cell.
7. A result of a closure that owns values counts as pointing into the closure, also if it is a copy of a reference that was moved in.
8. `replace(&r, *r.*)` is rejected, because the old value of `r` leaves while the new one was reached through it.
9. **A name is coarse.** After a call that changes one node of a chain, every node may have changed. If a function stores a part of an argument, such as `source.*.total`, the caller counts on all of `source.*`.
10. A fold does not tell the sides of deeper forks apart. So a function that gets the whole `tree` and returns the right side of its first fork gives back "some subtree" of that fork.

## 14. Open

1. The soundness is argued and tested, not proven.
2. The checker is not built for speed. One expression with dozens of nested calls took 21 seconds, because the number of names grows with each level.
