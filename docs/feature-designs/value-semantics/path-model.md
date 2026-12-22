# The path model

Status: draft of 2026-12-22. It covers the core only: numbers, structures, references, branches, loops and blocks. The new checker in `experiments/reference-checker/src/model/` implements it.

This is the short model. It replaces the exemptions of `core-model.md` (section 2.3 there) with a simpler idea: **a lock remembers the path that the code wrote, not the place in memory.**

## 1. Locks

A borrow makes a lock on its path. The lock counts while the reference is in use.

```matcha
var x = 1;
val w = &x;      // lock on `x`
val h = &w.*;    // lock on `w.*`, and `h` also carries the lock on `x`
h.* = 2;
```

1. A new reference carries its own lock and the locks of every reference that the code followed to reach it.
2. If the last followed reference is a read reference, the locks of the references before it are not needed. The code could also have copied that read reference out first.
3. So `h.* = 2` needs no exemption: no lock is on the path `h.*`.
4. `w.* = 2` conflicts with the lock on `w.*`. `x = 2` conflicts with the lock on `x`. The checker sees both from the paths alone.
5. A new value for `w` ends the locks on paths that start with `w`, because `w.*` now names another place. The old place stays safe: `h` still carries the lock on `x`.

## 2. Basic operations

The checker translates each statement into these operations:

| Operation | Meaning |
|---|---|
| `borrow` | makes a reference and a lock |
| `copy` | copies a value, with the locks of the references in it |
| `move` | takes a value out of a name |
| `store` | puts a value into a place |
| `end` | ends the names of a block |

Later stages add one operation for calls.

## 3. What the checker knows

At each point the checker knows three things. Each one is a possible fact, so where paths meet, it takes the union. No fact is a guarantee, so a merge cannot get one wrong.

1. For each reference: where it may point, and which locks it carries.
2. Which locks still name their place (rule 5 of section 1).
3. Which names may have been moved.

## 4. In use

A reference is in use if a later operation may read it before it gets a new value.

1. To follow, copy, move or borrow a reference is to read it.
2. A reference in use keeps every reference in use that it can reach.
3. A value on its way into a place is in use until the store.

## 5. The general rules

| Rule | Text |
|---|---|
| L1 exclusive writer | While a write lock counts, no other path reads or writes the locked place. |
| L2 stable reader | While a read lock counts, nothing writes the locked place. |
| L3 no dangling | A name cannot end while a lock on it counts. |
| L4 write permission | A write needs a `var`, or write references only on its path. |
| L5 one owner | A moved name cannot be used until it gets a new value. Only a whole name can be moved. |

An operation touches a locked place in two cases:

1. The locked path is the start of the path that the operation uses.
2. The path that the operation uses is the start of the locked path. A store and the end of a name do not touch what is behind a reference. A copy, a move and a borrow do, because the new value gives access to it.

## 6. Known strictness

1. A reference that is copied, moved or borrowed counts as read, also if nothing follows it later.
2. After `outer.* = &outer.*.*;` with `val outer = &w;`, the name `w` stays locked for as long as its value is in use. The value in `w` was reached through `outer`, so it carries the lock on `w` itself. The older checker accepts this.
3. After `pair.g = &pair.f.*;`, the whole `pair` cannot be moved while `g` is in use. The lock is on `pair.f.*`, and a move would change that path.

## 7. Open

1. Lists, boxes, calls, closures, unions, explicit frees and arenas are missing.
2. The soundness is argued and tested, not proven.
