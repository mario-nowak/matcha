# Open question: references deep inside a structure

Date: 2026-12-23. Status: solved for changes behind write references, see "The decision". The rest of the document is the way there.

## The decision (2026-12-23)

The rule is in section 6 of `path-model.md`. It needs no new notation.

1. **An arrow without a field covers everything that the function can change behind the parameter.** The type decides which references it can mean. This is candidate A below.
2. **An arrow with a field covers this field of every value of the same type.** So `annotate(node: &Node { type -> known.* }, …)` holds for each node of the tree. This idea came up while testing A. It solves the main weakness of A: with several fields of the same type, the plain arrow means all of them.

No old example got a worse verdict. Two things stay open:

1. **A structure that is passed by value** and holds a write reference, such as `^house: House`, cannot have arrows. Pass `&House` instead.
2. **An old target stays possible.** After `set(&house, *x)`, the caller still counts on the old target of `data`, because the function may store on some paths only. This holds for all arrows.

## The problem

A signature can say where a field of a parameter or a result points. It cannot say that for a reference that is stored behind another reference.

```matcha
item Room = moving structure { data: *int; };
item House = moving structure { room: &Room; };

item set(house: &House { room -> value.* }, value: *int): unit = {
    house.*.room.*.data = value;    // Rejected, and no arrow helps.
};
```

The function is safe if the caller knows about the new reference. There are two forms of the problem:

1. **Known depth.** The place has a path, such as `room.*.data`.
2. **Unknown depth.** The place has no path. An example is a function that builds a list of nodes, and each node keeps a reference to `value`. The nodes can also have different types.

One way around it works today: the function returns the place, and the caller stores the value.

```matcha
val room = roomOf(&house);          // `-> house.*.room.*`
room.*.data = *x;
```

## The candidates

Only A is tested in the prototype.

### A. A plain arrow covers everything behind it

```matcha
item set(house: &House -> value.*, value: *int): unit
```

The arrow applies to every reference that `house` leads to, at any depth, if its type fits. Braces make it more precise.

- For: no new notation. One rule for both forms.
- Against: in real code, many fields have the same type, such as `text`. Then the type does not help. With write references, too many possible targets lead to many rejections.

### B. Name the type and the field

```matcha
item set(house: &House { Room.data -> value.* }, value: *int): unit
```

The arrow applies to the `data` of every `Room` that `house` leads to.

- For: precise for each field, at any depth and for different types. It fits the folds in the checker, which also stand for "some `Node` further on".
- Against: new notation. It cannot tell two rooms of one house apart.

### C. Optional origins on types

```matcha
item Room[D: origin] = moving structure { data: *int -> D; };
item House[R: origin, D: origin] = moving structure { room: &Room[D] -> R; };
```

This is the idea of Rust's lifetimes, but an origin can be a concrete place, such as `View[point.*.x]`.

- For: the most precise one. The type hands the information on, so depth does not matter.
- Against: each type around a `Room` needs the parameters too.
- Against: an origin in a type is fixed, but our arrows change over time. The checker accepts the program below, and Rust rejects the same program.

```matcha
var view = View { value = *a };
view.value = *b;
a = 5;
val after = view.value.*;
```

- Test first: `set(&house, *x)` after `house` pointed to `y`. The origin must grow from `y` to "`x` or `y`". If that does not work, the candidate fails.

## Ideas that are out

1. **Alternatives with `|`**, such as `{ first -> x.* } | { first -> y.* }`. The example for it, a function that returns two write references in either order, is accepted without it. A body cannot return two writers of one place, so the caller may rely on that. Alternatives would also break the rule that a merge is a union.
2. **A second relation such as `in arena`.** It says the same as an arrow into the arena.
3. **Lifetime names on every signature.** They cannot name a single field, such as `stock.*.count`.

## What real programs showed (2026-12-23)

The programs are in `experiments/reference-checker/examples/programs/`. They have the structure of real code, but texts and conditions are only stand-ins.

| Program | Result |
|---|---|
| JSON parser, the tree owns its texts | accepted at the first attempt |
| JSON parser, the texts point into the input | accepted, with one arrow that claims too much (point 1) |
| Small compiler with a syntax tree in an arena, and names that point into the source | accepted since the change in point 2 |
| Recursive function that sets the type of each node, the nodes own their children | accepted |
| The same function, but the nodes refer to each other, as in an arena | accepted since the decision above. Before, no signature helped (point 4) |

1. **A signature cannot say "points nowhere".** `parseNumber` returns a `Json` without any text. The type can hold a reference, so an arrow is required, and it must name something.
2. **An arrow on a `*Arena` parameter was not allowed.** So no function could make a node that keeps a reference to the source text. This is solved: a read reference to the owner of new places may have arrows, see section 12 of `path-model.md`.
3. **A signature cannot name what the elements of a list point to.** Only `-> scope.*.*` works, and it covers every reference in `scope`.
4. **Changing linked nodes in a recursive function** is the problem of this document. The decision above solves it.

## Settled on the way

1. **`Arena`, `Box` and `List` are library types.** The checker must not know them by name. For `Arena` this is done: it is ordinary code in the prototype. `Box` and `List` are still built in.
2. **`new` belongs to the function, not to the type.** `-> new arena.*` means a fresh place that belongs to `arena` and that nobody else can reach. Section 12 of `path-model.md` states the rule.
3. **Only code that hands out raw memory is unsafe.** The prototype marks it with `trusted`. It must promise that a `new` place is really new, because the checker cannot see that. See open point 20.5 in `open-points.draft.mt`.

## Open: an arena as an allocator

A list keeps its elements in its own memory. So a list cannot be in an arena: the arena frees its memory without looking inside, and the elements of the list would leak. A node with many children must chain them.

The way out is that the list takes its memory from the arena. Then everything goes at once. This needs answers to two questions:

1. An allocator can then end before the program does. So a function that allocates must say that its result depends on the allocator, such as `item createSquare(allocator: Allocator): Polygon -> allocator.*`.
2. A list in an arena needs no `free`. The type `List` does not show where its memory comes from, so the checker still asks for one.
