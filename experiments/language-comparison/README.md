# Matcha, Rust and Mojo side by side

Twenty examples in three languages: sixteen short snippets in `snippets/`, and four larger programs in `programs/`. The question is whether Matcha's arrows stay readable in real code.

Each folder holds:

| File | Content |
|---|---|
| `matcha.mt` | What the language should look like. It uses the notation of `learning-matcha-systems-draft2.mt`. |
| `check.mt` | The same idea in the notation of the prototype, so that the reference checker can decide it. |
| `rust.rs`, `mojo.mojo` | The versions for the real compilers. |
| `*-fixed.*` | A version that works, if the first one does not. |
| `origins.mt` | The Matcha version with origins, a proposal. Where it is missing, the code is the same as `matcha.mt`. |

## Limits

1. `matcha.mt` is not checked itself. Only `check.mt` is.
2. Some signatures use ideas that the checker does not know yet. `notes.json` marks them with `planned`:
   - An arrow on a returned reference, such as `*Link { target -> value.* } -> new arena.*`.
   - `{ Node.name -> text.* }` for the `name` of every node. `{ name -> text.* }` then means only this node.
   - A result without an arrow holds no reference.
3. `check.mt` of the first two programs comes from `experiments/reference-checker/examples/programs/`. It has the same structure as `matcha.mt`, but not the same code.
4. `support/bumpalo.rs` stands in for the crate of the same name. `support/arena.mojo` is hand-made, because Mojo has no arena in its standard library.

## Use

`node run.mjs [path to mojo]` runs every version and writes `results.json`. It needs Node 24 and `rustc`. Then `node build-page.mjs` builds three pages: `index.html` with a judgement, `neutral.html` with descriptions only, and `origins.html`, which adds a column for the origins. No checker knows that notation. Its verdicts are those of `check.mt`, and its notes are in `origins.json`.
