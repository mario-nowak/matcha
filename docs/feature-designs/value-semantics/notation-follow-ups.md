# Follow-ups on the notation for references

Date: 2026-12-23. Status: open thoughts, nothing here is decided. Start with "Where to continue".

## Where we stand

1. **The model works.** The checker finds no hole, and an arena is an ordinary library type.
2. **The notation reads well in functions.** That is the result of a reading test with 16 snippets.
3. **It gets long when data holds references,** as in a syntax tree. That is the open problem.

## Where to continue

Test one thing in the prototype: **origins on types, and a reference that gets a new target.**

```matcha
item Node[names, comments] = moving structure { name: *int -> names; comment: *int -> comments; };
item rename[names, comments](node: &Node[names, comments], text: *int -> names): unit = { node.*.name = text; };
```

First, all names point to `old`. After `rename(&first, *fresh)`, one points to `fresh`. So `names` must grow from `old` to "`old` or `fresh`". Rust is strict here, because a lifetime is a fixed part of the type. If it works in the prototype, the combination below is promising. If not, origins do not help.

## The idea that looks best now: combine both

1. **Functions name concrete places,** as they do now: `-> stock.*.count`. Eleven of the twenty comparison programs need nothing else.
2. **Only types that hold references get origins.** The type carries them once, and signatures stay short:

```matcha
arrows    item check(node: &Node { Node.type -> scope.*.* }, scope: &Scope { Symbol.name -> node.*.*, Symbol.type -> scope.*.* }): *Type -> scope.*.* ! TypeError
origins   item check[names, types](node: &Node[names, types], scope: &Scope[names, types]): *Type -> types ! TypeError[names]
```

Open points of this idea:

1. **The arrow would have two meanings.** `view: &View -> value.*` means "points there after the call". `text: *int -> names` means "points there already".
2. **There is more notation in total,** because each type repeats `[names, types]`. About a third of it is repetition. A type inside another one could take over the same names: `form: Form` instead of `form: Form[names, types]`.
3. **An alternative with less change:** a type gives its references a group name, such as `structure { … } refs { names = Form.Name, Call.callee }`. A signature then says `{ names -> parser.*.source[_] }`.

## Findings of the reading test

1. **The arrow stands at the wrong place** for a new value in an arena. Not the arena points to `value`, but the returned `Link`: `*Link { target -> value.* } -> new arena.*`.
2. **Depth must be visible.** `{ name -> … }` covers only this node. `{ Node.name -> … }` covers every node. The checker reads the first one as the second one today.
3. **An arrow without a field must not include deeper nodes.** The checker does that today.
4. **`moving` does not say whether a value must be freed.** It only says that it cannot be copied.
5. **`*` and `&` were mixed up once.** In Zig, `*T` can be written. In Matcha it is read-only.
6. **`new arena.*` stays as it is.** Leaving out `.*` was considered and rejected, because `arena` is only the pointer.

## Points of an independent reader

A fresh session read the comparison without knowing our opinions.

1. **Errors can hold references, and no signature says so.** `return .UnknownName(name)` keeps a text. We never thought about this. Origins solve it with `TypeError[names]`.
2. **A missing arrow is unclear.** Sometimes it is an error, sometimes it means "points nowhere", and sometimes the checker works it out.
3. **Arrows show private fields.** Renaming `entries` changes a public signature.
4. **`.*.*` is unclear.** Is it "everything behind it", or two steps?
5. **`^` is not used in the same way everywhere.** `append(^value)` has it, `Json.List(values)` does not.

## Other open questions

1. **Is an arena an allocator?** Then a list can be in an arena, but each function that allocates must say what its result depends on. See `deep-references.md`.
2. **`defer free(^x)` keeps references in `x` in use** until the end of the block, although a free does not follow them. So the checker rejects safe programs, such as snippet 13 with a `defer free`. This may be needlessly strict.

## Known mistakes in the comparison pages

The files are in `experiments/language-comparison/`.

1. `lookUp` in the Matcha type checker searches from the front. It must search from the back, as Rust and Mojo do.
2. The fixed Rust cache also has a changed `main`. The page does not say so. With the original `main`, it still does not compile.
3. Snippet 13 in Matcha is rejected because of its `defer free`.
4. Snippets 3, 5, 14 and 15 do not show a way around the Rust errors.
5. In snippets 5 and 14, "Works" for Mojo looks better than it is, because Mojo does not check these writes at all.

## Pages

1. With opinions: https://claude.ai/artifact/XiCEw6sQGTZZ6imPBvjaS5
2. Neutral: https://claude.ai/artifact/9NXWiPApekKPGGhJJfsK6y
3. With a column for origins, whose verdicts are only predictions: https://claude.ai/artifact/FNrJWXddz6nCqxRvyrPu8R
