# Reading questions

You get 12 short programs, `01` to `12`, in one language. Answer the same three questions for each program. Do not run any tool. Read the code only.

Count lines from 1 at the top of each file.

## The questions

1. Is the program accepted by the compiler or checker? Answer `yes` or `no`.
2. If not, which line has the first error? Give the line number. If the program is accepted, write `-`.
3. At the `// MARK` line, which named variables or places can the marked reference point into? List them.

## How to answer question 3

1. The `// MARK` comment names one reference, for example `// MARK: result`.
2. List every place that conflicts with the marked reference: a write to that place right after the `// MARK` line is an error while the marked reference is still used later.
3. This includes the place the reference points at, and places reached through references stored there.
4. Use the names in the program. Name a whole variable, such as `home`, or one field, such as `line.end`, when only that field conflicts.
5. If the reference points at a value inside an arena or a list, name the arena or the list.
6. If no place conflicts, write `none`.

Answer question 3 for every program, also for a program with an error. The `// MARK` line always comes before the first error.

## Answer form

Copy this table and fill in one row for each program.

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | | | |
| 02 | | | |
| 03 | | | |
| 04 | | | |
| 05 | | | |
| 06 | | | |
| 07 | | | |
| 08 | | | |
| 09 | | | |
| 10 | | | |
| 11 | | | |
| 12 | | | |

Optional: add one line per program on how sure you are (`sure`, `unsure`, `guess`).
