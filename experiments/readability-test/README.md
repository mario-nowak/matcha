# Readability and agent test

A test of the claim behind Matcha's references: arrows that name places, such as `-> items[_]`, are easier to read and to write than Rust's lifetime variables, such as `'a`. Nobody has measured this yet. The test compares Matcha with Rust only, because Rust is the established language with the same guarantees.

The Matcha side uses the small language of `experiments/reference-checker`, because its checker can decide every answer. It has the same rules and arrows as the drafts, but fewer features.

## Part A: reading

1. `reading/` holds pairs of short programs: `NN.mt` in Matcha and `NN.rs` in Rust, with the same meaning. Some pairs are accepted, and some have one error.
2. Each reader answers the same questions for each program:
   - Is the program accepted?
   - If not, which line is the first error?
   - At a marked line, which places can a marked reference point into?
3. Each reader sees one language only, so a reader cannot learn from the other version.
4. The answer key comes from the tools, not from opinion: the Matcha checker (`npm run check`) and `rustc`.
5. Readers are fresh agents without tools, and the user. A Matcha reader gets `primer.md`, because the language is new. A Rust reader gets nothing, because models and most programmers know Rust.
6. The measure is the share of correct answers per language, and per question kind.

## Part B: writing

1. `writing/tasks.md` lists tasks that both languages can express: a function that returns a reference into one of its arguments, a structure of references, a tree in an arena, a union with `match`, and cleanup on errors.
2. A fresh agent gets one task and one language. A Matcha writer also gets `primer.md`.
3. The writer may run the checker or `rustc` and fix errors until the program is accepted.
4. The measures:
   - rounds until it is accepted
   - whether the final program does the task, checked by a reviewer and by the Matcha interpreter or Rust tests
   - lines and annotations in the final program
   - whether the writer used an escape hatch (`unsafe`, `clone`, `Rc`, or indices instead of references)

## Limits to keep in mind

1. Models were trained on a lot of Rust and no Matcha. That favours Rust. That is the real situation of a new language, so the test keeps it.
2. The Matcha side is a small model of the language, not the full drafts.
3. Small numbers. A pilot shows whether the test works, not who wins.

## Files

| File | Content |
|---|---|
| `primer.md` | What a Matcha reader or writer gets: the small language and its rules, without answers |
| `reading/NN.mt`, `reading/NN.rs` | The program pairs |
| `reading/questions.md` | The questions, the same for both languages |
| `reading/answers.md` | The answer key, with the tool output behind each answer. Readers never see it. |
| `writing/tasks.md` | The writing tasks |
| `results/` | The answers of each reader and writer, and the scores |
