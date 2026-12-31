# Tricky cases for the notation

Date: 2026-12-31. This page tests D21 of `decision-record.md` on cases that can break a notation. The Zig and Rust versions compile. The Matcha versions follow the drafts, and no compiler has checked them.

Each verdict is about reading and writing the code, not about what the checker can prove.

## Result

| Verdict | Cases |
|---|---|
| Good | 2, 3, 4, 5, 6, 8, 9, 11 |
| A small cost | 7: lending a write slice needs `[&..]` |
| Heavy or hard to read | 10: a slice of references with a named place. 12: a callback that may write. |
| A problem | 1: `buffer[&start..end]` reads like a reference to `start` |

No case is impossible to write. The four types and `?T` hold up well. The problem in case 1 is about one spelling. Two ways out were found, but neither was convincing, so the write form of a slice is open again (D21):

1. **A space after the sign:** `buffer[& start..end]`. Nothing else changes, and a formatter can enforce it.
2. **Two steps:** `buffer[&]` is a write slice of the whole array, and `buffer[&][start..end]` is a part of it. It looks exactly like the type `[&]T`. Then a part must keep the access of its source, and a `[&]T` must fit where a `[]T` is expected. So this changes two rules of D21.

## 1. Fill a part of a buffer, and read what was filled

```matcha
item fill(target: [&]u8, value: u8): i64 = {
    for byte in target {
        byte.* = value;
    }
    target.length
};

item run(start: i64, end: i64): i64 = {
    var buffer: [8]u8 = [0, 0, 0, 0, 0, 0, 0, 0];
    val count = fill(buffer[&start..end], 7);
    sum(buffer[start..start + count])
};
```

```zig
fn fill(target: []u8, value: u8) usize {
    for (target) |*byte| byte.* = value;
    return target.len;
}

fn run(start: usize, end: usize) u64 {
    var buffer: [8]u8 = @splat(0);
    const count = fill(buffer[start..end], 7);
    return sum(buffer[start .. start + count]);
}

fn sum(bytes: []const u8) u64 {
    var total: u64 = 0;
    for (bytes) |byte| total += byte;
    return total;
}
```

```rust
fn fill(target: &mut [u8], value: u8) -> usize {
    for byte in target.iter_mut() {
        *byte = value;
    }
    target.len()
}

fn run(start: usize, end: usize) -> u64 {
    let mut buffer = [0u8; 8];
    let count = fill(&mut buffer[start..end], 7);
    sum(&buffer[start..start + count])
}

fn sum(bytes: &[u8]) -> u64 {
    bytes.iter().map(|byte| u64::from(*byte)).sum()
}
```

**Verdict: a problem.** `buffer[&start..end]` reads like a write reference to `start`, because `&start` alone means exactly that. With `&0..2` this was only a small oddity. With a name, it is misleading. The parser has no problem, because a reference can never be an index.

## 2. Move a slice forward

```matcha
item skipSpaces(text: &[]u8): unit = {
    while text.*.length > 0 and text.*[0] == ' ' {
        text.* = text.*[1..];
    }
};
```

```zig
fn skipSpaces(text: *[]const u8) void {
    while (text.len > 0 and text.*[0] == ' ') {
        text.* = text.*[1..];
    }
}
```

```rust
fn skip_spaces(text: &mut &[u8]) {
    while !text.is_empty() && text[0] == b' ' {
        *text = &text[1..];
    }
}
```

**Verdict: good.** `&[]u8` and `[&]u8` say clearly which of the two can change.

## 3. Find an element, or nothing

```matcha
item User = structure { id: i64; age: u8; };

item find(users: []User, id: i64): ?*User -> users[_] = {
    for user in users {
        if user.*.id == id { return user; }
    }
    none
};
```

```zig
const User = struct { id: i64, age: u8 };

fn find(users: []const User, id: i64) ?*const User {
    for (users) |*user| {
        if (user.id == id) return user;
    }
    return null;
}
```

```rust
struct User {
    id: i64,
    age: u8,
}

fn find(users: &[User], id: i64) -> Option<&User> {
    users.iter().find(|user| user.id == id)
}
```

**Verdict: good.** `?*User` is as short as in Zig. The arrow is the price for knowing where the result points. The word for "nothing" is not decided.

## 4. Fill an optional in place

```matcha
item ensure(slot: &?i64): unit = {
    if slot.* == none { slot.* = 1; }
};
```

```zig
fn ensure(slot: *?i64) void {
    if (slot.* == null) slot.* = 1;
}
```

```rust
fn ensure(slot: &mut Option<i64>) {
    if slot.is_none() {
        *slot = Some(1);
    }
}
```

**Verdict: good.** `&?i64` and `?&i64` are easy to tell apart.

## 5. Swap two elements

```matcha
item swapAt(values: [&]i64, first: i64, second: i64): unit = {
    val old = values[first];
    values[first] = values[second];
    values[second] = old;
};
// swap(&numbers[0], &numbers[1]) is rejected: the checker does not tell indexes apart.
```

```zig
fn swapAt(values: []i64, first: usize, second: usize) void {
    std.mem.swap(i64, &values[first], &values[second]);
}
```

```rust
fn swap_at(values: &mut [i64], first: usize, second: usize) {
    values.swap(first, second);
}
```

**Verdict: good.** Rust has the same limit and solves it with a library function.

## 6. Write to two halves at once

```matcha
item splitWorks(numbers: [&]i64): unit = {
    val halves = splitAt(numbers, 2); // library function with unsafe code
    halves.left[0] = 1;
    halves.right[0] = 2;
};
// numbers[&..2] and numbers[&2..] together are rejected, for the same reason as in case 5.
```

```zig
fn splitWorks(numbers: []i64) void {
    const left = numbers[0..2];
    const right = numbers[2..];
    left[0] = 1;
    right[0] = 2;
}
```

```rust
fn split_works(numbers: &mut [i64]) {
    let (left, right) = numbers.split_at_mut(2);
    left[0] = 1;
    right[0] = 2;
}
```

**Verdict: good.** The notation is not the limit here. `splitAt` must be in the library.

## 7. Lend a write slice twice

```matcha
item clearTwice(target: [&]u8): unit = {
    clear(target[&..]); // lends it for the call
    clear(target);      // gives it away, because this is the last use
};
```

```zig
fn clearTwice(target: []u8) void {
    clear(target);
    clear(target);
}

fn clear(target: []u8) void {
    @memset(target, 0);
}
```

```rust
fn clear_twice(target: &mut [u8]) {
    clear(target);
    clear(target);
}

fn clear(target: &mut [u8]) {
    target.fill(0);
}
```

**Verdict: a small cost.** Rust lends silently here. In Matcha, forgetting `[&..]` in the first call is an error. That matches `&writer.*` for a single value.

## 8. A row of a grid

```matcha
item clearRow(grid: &[3][4]u8, row: i64): unit = {
    clear(grid.*[row][&..]);
};
```

```zig
fn clearRow(grid: *[3][4]u8, row: usize) void {
    @memset(&grid[row], 0);
}
```

```rust
fn clear_row(grid: &mut [[u8; 4]; 3], row: usize) {
    grid[row].fill(0);
}
```

**Verdict: good.** The access stays in one line from left to right.

## 9. A structure with a write slice in it

```matcha
item Writer[target] = moving structure {
    rest: [&]u8 -> target;

    item write(self: &Self, byte: u8): unit = {
        self.*.rest[0] = byte;
        self.*.rest = self.*.rest[&1..];
    };
};
```

```zig
const Writer = struct {
    rest: []u8,

    fn write(self: *Writer, byte: u8) void {
        self.rest[0] = byte;
        self.rest = self.rest[1..];
    }
};
```

```rust
struct Writer<'target> {
    rest: &'target mut [u8],
}

impl<'target> Writer<'target> {
    fn write(&mut self, byte: u8) {
        let rest = std::mem::take(&mut self.rest);
        rest[0] = byte;
        self.rest = &mut rest[1..];
    }
}
```

**Verdict: good, with one doubt.** It reads better than in Rust, which needs a trick with `take`. It is open whether the checker accepts the last line, because the new slice replaces its own source.

## 10. A list of references

```matcha
item adults[users](people: []User -> users, found: &List<*User -> users>): unit = {
    for person in people {
        if person.*.age >= 18 { found.append(person); }
    }
};
item firstAge[users](people: [](*User -> users)): u8 = people[0].*.age;
```

```zig
fn firstAge(people: []const *const User) u8 {
    return people[0].age;
}
```

```rust
fn first_age(people: &[&User]) -> u8 {
    people[0].age
}
```

**Verdict: heavy.** `[](*User -> users)` needs parentheses, because an arrow could belong to the slice or to the reference. Without a name, `[]*User` is enough for a parameter, and that is the common case.

## 11. Bits next to references

```matcha
item isSet(flags: *u32, mask: u32): boolean = (flags.* & mask) != 0;
item combine(high: u16, low: u16): u16 = (high << 8) | low;
item square(value: *i64): i64 = value.* * value.*;
```

```zig
fn isSet(flags: *const u32, mask: u32) bool {
    return flags.* & mask != 0;
}

fn combine(high: u16, low: u16) u16 {
    return (high << 8) | low;
}

fn square(value: *const i64) i64 {
    return value.* * value.*;
}
```

```rust
fn is_set(flags: &u32, mask: u32) -> bool {
    *flags & mask != 0
}

fn combine(high: u16, low: u16) -> u16 {
    (high << 8) | low
}

fn square(value: &i64) -> i64 {
    *value * *value
}
```

**Verdict: good.** `value.* * value.*` has many dots and stars, as in Zig. Rust is not better here.

## 12. A callback that may write

```matcha
item forEach(values: [&]i64, action: *(value: &i64) => unit): unit = {
    for value in values { action(value); }
};
forEach(numbers[&..], *(value: &i64) => { value.* += 1; });
```

```zig
fn forEach(values: []i64, action: *const fn (value: *i64) void) void {
    for (values) |*value| action(value);
}
```

```rust
fn for_each(values: &mut [i64], action: impl Fn(&mut i64)) {
    for value in values.iter_mut() {
        action(value);
    }
}
```

**Verdict: hard to read.** `*(value: &i64) => unit` starts with a sign for the closure and has another one for the argument. Closures come in stage 10, so there is time to look at it again.
