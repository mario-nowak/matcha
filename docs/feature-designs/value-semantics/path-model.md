# The path model

Status: draft of 2026-12-22. It covers numbers, structures, references, branches, loops, blocks, functions, boxes, lists, unions and recursive types. The new checker in `experiments/reference-checker/src/model/` implements it.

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
| `call` | gives new references to a result, and to places behind the arguments |
| `leave` | returns from a function body |

## 3. What the checker knows

At each point the checker knows three things. Each one is a possible fact, so where paths meet, it takes the union. No fact is a guarantee, so a merge cannot get one wrong.

1. For each reference: where it may point, and which locks it has.
2. Which locks are up to date. Two borrows of the same path are two locks, because only one of them may be outdated.
3. Which names may have been moved.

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
| L6 honest signature | When a function returns, every reference that the caller can see is one that the caller already had, or the arrows name every way to its target. |

An operation touches a locked place in two cases:

1. The locked path is the start of the path that the operation uses.
2. The path that the operation uses is the start of the locked path. A store and the end of a name do not touch what is behind a reference. A copy, a move and a borrow do, because the new value gives access to it.

## 6. Calls

A call needs no rule of its own. **An arrow is a borrow through the argument.**

```matcha
item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };
val held = countOf(&depot);      // like `val held = &depot.count;`
```

1. The call puts each argument into a temporary, such as `%1 = &depot`.
2. The result is a borrow of `%1.*.count`. Its names include `depot.count`, by section 1.
3. With several arrows, the result may be any of these borrows.
4. An arrow on a parameter stores such a borrow behind the argument. The old reference may stay there, because the body may store on some paths only.
5. If an arrow names a larger place than the result type, the result may be each part of the place that has the type.

A function body is checked once:

1. At the start, each reference that a parameter reaches points at its own unknown place in the caller.
2. At each return, L6 compares the references with the signature.
3. The arrows must name every way to the target that can write. After `slot.* = b;`, the result `*slot.*.*` needs the arrows `-> b.*, slot.*.*`. With `-> b.*` alone, the caller would not know that it can write the place through `slot`.
4. A body cannot hand out a writer and another reference to the same place. L1 and L2 reject it by rule 4 of section 4. A call relies on that.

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

The third point is why L6 speaks about references that the caller **already had**. A function may move the caller's references around in a list. It may not make a new writer from one of them without an arrow, because the caller would not know about the link.

## 8. Unions and recursive types

A union needs no rule of its own. Each case is an inner part of the union, like a field. `match` borrows the part of each case, and every arm counts as possible.

A recursive type is harder, because its paths never end: `tree.left.left.left`. So the checker folds a path that enters the same type again:

| Fold | Meaning |
|---|---|
| `tree.~Tree` | some `Tree` deeper inside `tree`, through one step or many |
| `node.~*Node` | some `Node` further on, behind at least one reference |

1. A fold does not name one place for sure. So the three points about elements in section 7 hold for folds too.
2. A lock with a fold touches every place that the fold may stand for.
3. The path that the code writes is never folded. So `left` and `right` of one fork can be borrowed at the same time.

A call needs care, because a function sees less than its caller. The caller may know three nodes as `one`, `two` and `three`. In the function, all nodes after the first one are the same fold.

1. An arrow counts in its folded form, for the function and for the caller. So `-> first.*.next.More.*` means any node after the first one.
2. If a function may write to folded places, the caller counts their references as mixed. The function may have copied a reference from `three` to `two`, and it cannot tell them apart.

## 9. Known strictness

1. A reference that is copied, moved or borrowed counts as read, also if nothing follows it later.
2. After `pair.g = &pair.f.*;`, the whole `pair` cannot be moved while `g` is in use. The lock is on `pair.f.*`, and a move would change that path.
3. After `slice[0] = &slice[0].*;`, the list counts as linked, although the new reference replaces its own source.
4. A store through a reference, such as `slot.* = other;`, does not end the use of the old value. So the old value still counts as in use before the store.

## 10. Open

1. Closures, type parameters, failing functions, explicit frees and arenas are missing.
2. The soundness is argued and tested, not proven.
