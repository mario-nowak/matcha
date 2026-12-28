# Pilot results (2026-12-20)

Eight fresh agents of the same model. The four readers ran no tools, and the four writers could run only the check script.

## Reading: correct answers out of 12 per question

| Reader | 1. Accepted? | 2. First error line | 3. Places | Total |
|---|---|---|---|---|
| Matcha 1 | 12 | 12 | 12 | 36 / 36 |
| Matcha 2 | 12 | 12 | 12 | 36 / 36 |
| Rust 1 | 12 | 12 | 10 | 34 / 36 |
| Rust 2 | 12 | 12 | 12 | 36 / 36 |

The two misses of Rust 1 are in pairs 05 and 06. In both, a structure has one lifetime `'a` for two fields, so a reference through one field also blocks the other field. The reader named only the field the reference really points into. That is the kind of error the Matcha design expects from lifetimes. Rust 2 saw it, but marked both answers as unsure.

The two Matcha readers gave the same answers, word for word. Their unsure answers were about gaps in the primer, not about the arrows:
- whether a call that returns a value can stand alone
- `view[1]` against `*view[1]`
- whether an arrow `shape.*.Spot.*` covers the union itself
- whether a borrow of the whole arena conflicts with a new cell

## Writing: rounds until accepted

| Task | Matcha | Rust |
|---|---|---|
| 1. Reference into the longer of two lists | 1 | 1 |
| 3. Tree in an arena with a `new`-style result | 1 | 1 |

All four writers passed on their first try.

## What the pilot shows

1. **The test works.** The answer key holds, the readers keep to one language, and the scores can be counted.
2. **The test is too easy.** Scores are at the ceiling, so it cannot tell the languages apart. Two agents of the same model also answer the same way, so two readers per language count as little more than one.
3. **An agent can read and write Matcha from a 223-line primer.** It scored as well as Rust readers did, and it needed no extra rounds when writing. That is the main result of the pilot, and it counts against the fear that a new language is unreadable for agents.
4. **The predicted weakness of lifetimes appeared once:** one lifetime for a whole structure. One pilot reader is not evidence.
5. **The task 3 primer example is close to the task.** That may have helped the Matcha writer.

## For the real run

1. Harder reading programs: longer, with several references in play, and with traps such as reborrows and stored references.
2. More and different readers: a smaller model, and the user as the human data point.
3. Harder writing tasks, with primer examples that are further from the tasks.
4. Fill the primer gaps the readers named.
