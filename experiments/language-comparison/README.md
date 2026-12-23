# Matcha, Rust and Mojo side by side

Twenty examples in three languages: sixteen short snippets in `snippets/`, and four larger programs in `programs/`. The question is whether Matcha's notation for references stays readable in real code.

Each folder holds:

| File | Content |
|---|---|
| `matcha.mt` | What the language should look like. It uses the notation of `learning-matcha-systems-draft2.mt`. |
| `check.mt` | The same idea in the notation of the prototype, so that the reference checker can decide it. |
| `rust.rs`, `mojo.mojo` | The versions for the real compilers. |
| `*-fixed.*` | A version that works, if the first one does not. |

## Limits

1. `matcha.mt` is not checked itself. Only `check.mt` is.
2. The signatures in `check.mt` are the ones of `matcha.mt`. Errors with a reference inside, such as `TypeError[names]`, are missing there, because the prototype has no values in errors.
3. `check.mt` of the first two programs comes from `experiments/reference-checker/examples/programs/`. It has the same structure as `matcha.mt`, but not the same code.
4. `support/bumpalo.rs` stands in for the crate of the same name. `support/arena.mojo` is hand-made, because Mojo has no arena in its standard library.

## Use

`node run.mjs [path to mojo]` runs every version and writes `results.json`. It needs Node 24 and `rustc`. Then `node build-page.mjs` builds two pages: `index.html` with a judgement, and `neutral.html` with descriptions only.
