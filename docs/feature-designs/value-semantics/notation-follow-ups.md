# Follow-ups on the notation for references

Date: 2026-12-23. The notation is decided, and the prototype checker uses it. This page lists what is still open.

Updated on 2026-12-31: D21 in `decision-record.md` decides the notation for optionals, read slices and bit operations. How an expression makes a write slice is open. Point 5 below is solved, because `^` is gone from parameters and calls.

## The decision

1. `->` says where a reference points: `*int -> source`, `&int -> stock.*.count`, `*Link[value.*] -> new arena.*`.
2. `[...]` gives a type the places that it needs inside. Types and functions declare such names in brackets.
3. Arrows on parameters with a field, such as `{ target -> value.* }`, are gone.
4. A reference to a reference needs parentheses: `*(*int -> names) -> nodes`. This is rare. In the twenty comparison programs and in draft 2 it never occurs, and once in the older drafts: `Array: [](*Node[nodes, source] -> nodes) -> nodes`.

Section 6 of `path-model.md` has the rules.

### What was considered

1. **Brackets for everything:** `*[left.*, right.*] int`. Rejected, because the place separates the star from the type.
2. **A chain of arrows:** `**int -> near -> old`. Rejected, because it does not compose. If a type goes into another one, the result must contain it unchanged.
3. **A word instead of the arrow:** `*int in source`. It reads well, but `in new arena.*` sounds as if the arena is new.
4. **Places at the end of the signature,** with `where`. It makes each signature longer, and it does not work in a type.

A reference has a star, a type and a place. A notation cannot have the star next to the type, compose, and never need parentheses. We gave up the last one, because it almost never matters.

## Open points

1. **Methods inside a type.** `Self` then already has the names, so `next(self: &Self): *int -> source` needs no brackets of its own. This removes most of the repetition. The prototype has no methods, so it is not tested.
2. **Errors that hold references.** `return .UnknownName(name)` keeps a text. The error type is a type like any other, so `TypeError[names]` says it. The prototype has no values in errors, so it is not tested.
3. **Function types cannot name places.** So a closure cannot store an argument. `map` needs a way to say that its result may come from the closure.
4. **Private fields.** A name in brackets does not show which field it belongs to. A path such as `cache.*.entries.*` still does.
5. **`^` is not used in the same way everywhere.** `append(^value)` has it, `Json.List(values)` does not.
6. **Is an arena an allocator?** Then a list can be in an arena, but each function that allocates must say what its result depends on. See `deep-references.md`.
7. **`defer free(^x)` keeps references in `x` in use** until the end of the block, although a free does not follow them. So the checker rejects some safe programs. This may be needlessly strict.

## Findings of the reading tests

1. **The names of places can mislead.** `Node[names, comments]` was once read as "the place inside the node where the comments are". It means the place that the comments point to, outside of the node.
2. **The bodies read calmly.** The density is in the signatures.
3. **`moving` does not say whether a value must be freed.** It only says that it cannot be copied.
4. **`*` and `&` were mixed up once.** In Zig, `*T` can be written. In Matcha it is read-only.
5. **`create(self: *Self, …)` was a surprise,** because `create` changes the arena. `&` would promise less: it allows a change of everything in the arena, so an older value could not stay in use.

## Pages

The comparison with Rust and Mojo is in `experiments/language-comparison/`. The published pages still show the old notation:

1. With opinions: https://claude.ai/artifact/XiCEw6sQGTZZ6imPBvjaS5
2. Neutral: https://claude.ai/artifact/9NXWiPApekKPGGhJJfsK6y
3. With a column for origins: https://claude.ai/artifact/FNrJWXddz6nCqxRvyrPu8R
