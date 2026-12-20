# Reading test v2, answers for matcha-small

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | ship.velocity (through pilot, which is ship) |
| 02 | no | 29 | home |
| 03 | no | 26 | scores (through best, the list), limit |
| 04 | yes | - | first, second, note |
| 05 | yes | - | depot, market |
| 06 | no | 29 | targets (the list), north, south (reached through the list elements) |
| 07 | no | 25 | cursor.x |
| 08 | yes | - | bound, low, high |
| 09 | yes | - | depot.counts |
| 10 | yes | - | mill |
| 11 | no | 25 | config, fallback |
| 12 | yes | - | none (focus can point into road or rail, but focus is set again at line 29 before any later use) |

## Confidence

- 01: sure
- 02: sure
- 03: sure
- 04: unsure
- 05: sure
- 06: unsure
- 07: sure
- 08: unsure
- 09: unsure
- 10: unsure
- 11: sure
- 12: unsure

## What was hard to read

Closures were hard. I was not sure whether a closure that captures a name also covers what that name points to (programs 03 and 08). Reassignment was also hard: I counted a reference as dead after it is overwritten (programs 04 and 12). Chains such as `.*.*` and arrows such as `-> values[_].*` made the targets of a reference hard to follow (programs 05, 06, 10). In program 09 I was not sure if returning a reference through a local slice is allowed.
