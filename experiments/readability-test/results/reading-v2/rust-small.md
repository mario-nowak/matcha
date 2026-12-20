# Reading test: Rust programs 01 to 12

| Program | 1. Accepted? | 2. First error line | 3. Places the marked reference can point into |
|---|---|---|---|
| 01 | yes | - | ship (whole body, because steer reborrows all of *pilot; push points into ship.velocity) |
| 02 | no | 32 | home, shop |
| 03 | no | 27 | scores (the list that best points into), limit |
| 04 | yes | - | first, second, note, third (third shares lifetime 'a with focus) |
| 05 | yes | - | depot, market, harbor (values in route.stops) |
| 06 | no | 33 | targets (the list), north, south |
| 07 | no | 29 | cursor (whole value, because snap reborrows *editor.target), ruler (shares lifetime 'a with guide) |
| 08 | no | 30 | bound, low, high |
| 09 | no | 30 | depot (whole value, because reserve reborrows *keeper) |
| 10 | yes | - | mill (the actual target), dock and gate (same lifetime 'b) |
| 11 | no | 28 | config, fallback, jobs (jobs shares lifetime 'a with queue) |
| 12 | yes | - | none (focus is overwritten at 33 before its next use; it can point into road or rail) |

## Confidence

- 01: sure
- 02: sure for question 1 and 2; unsure for shop in question 3
- 03: sure
- 04: unsure
- 05: unsure
- 06: sure for questions 1 and 2; unsure for question 3
- 07: unsure
- 08: unsure
- 09: sure
- 10: guess
- 11: sure for questions 1 and 2; unsure for jobs in question 3
- 12: unsure

## What was hard to read

Shared lifetimes in one struct, such as `Layer<'a>`, `Cursor<'a>` and `Batch<'a>`, made the conflict sets hard to judge. Programs 07, 08 and 11 needed careful checks of where a loan starts and whether the reference is used again. I assumed edition 2021 closure captures and rustc's location-insensitive borrow regions for these answers.
