# Linearity, library containers and allocators

Date: 2026-12-27. Status: sketch. Nothing here has run in a checker. Every claim comes from reasoning.

The goal: `Box`, `List` and allocators are library code. The compiler knows no rule that names memory, a box or an arena. A value from a general allocator must be freed. A value from an arena needs no free, and it cannot be used after the arena ends.

## 1. Strictness of a type

There is one axis with three levels:

| Level | Copy | End without a consuming call | Move |
|---|---|---|---|
| plain | yes | yes | yes |
| `moving` | no | yes | yes |
| `linear` | no | no | yes |

1. **A type is as strict as what it contains.** For a structure, the fields decide.
2. A keyword sets the minimum. A structure with a field that is always moving or always linear must say so: `moving structure`, `linear structure`.
3. A type parameter can raise the level with no keyword. `Pair<int, File>` is linear, and `Pair<int, int>` is plain. This is conditional linearity.
4. A built-in type has no fields. So the language states for each one whether it contains its argument:

| Built-in type | Contains a `T`? | With `T = File` |
|---|---|---|
| `?T`, `[4]T` | yes | linear |
| `*T`, `[]T` | no, it points at a `T` of somebody else | plain |
| `&T`, `[&]T` | no | moving, by its own rule |
| `RawPointer<T>` | yes | linear |

5. The row for `RawPointer<T>` is a decision. "Yes" makes library containers work. It is also the careful choice: if the author says nothing, the compiler assumes the stricter case.
6. The rule is not "a type is as strict as its type arguments". `SliceIterator<File>` holds only `[]File -> elements`, so it stays plain.

Examples for each level that own no memory: a `Cursor` with a write reference is moving. A `Transaction` that must be committed or rolled back is linear.

## 2. Generics

1. A generic body is checked once, with `T` unknown. So it must work for a linear `T`.
2. A linear value of unknown type allows one thing: move it on. On every path, each `T` goes into the result, into a container, or into a call that takes it.
3. A constraint adds an ability:

| Signature | The body may | Types that fit |
|---|---|---|
| `<T>` | move | plain, moving, linear |
| `<T: Discardable>` | move, drop | plain, moving |
| `<T: Copyable>` | move, drop, copy | plain |

4. A method can carry its own constraint: `item free<T: Discardable>(self: Box<T, L>)`. The method exists only for the types that fit.
5. A modifier and a constraint are two sides of one contract. A modifier says "my values cannot do X". A constraint says "I need to do X with a `T`". `moving` means "not `Copyable`", and `linear` means "not `Discardable`".
6. **The default is strict:** a plain `<T>` may be linear. Then every generic library works with resources. Rust chose the other default, and that is the main reason why linear types could not be added to it later.

Two shapes for APIs follow:

1. An operation that would lose a `T` returns it, or asks for `Discardable`. `set` returns the old element. `clear` needs `T: Discardable`.
2. An operation that can fail takes its `T` after the last point of failure. A failure is a path too, and on that path the function still holds the `T`.

## 3. The unsafe layer

"Owns memory" is not a concept of the compiler. It splits into four facts:

1. Nobody may copy the value, and somebody must consume it: `linear`.
2. Nobody outside can touch the pointer: `opaque` with a private field.
3. A reference to the content ends before the container does: a signature with `-> self.*`.
4. The memory is really allocated and released: the bodies, in unsafe code.

The compiler checks 1 to 3 and trusts 4. The boundary of trust is the type, not the `unsafe` block, as in Rust.

The primitives:

1. `RawPointer<T>`: an address of a `T`. Safe code can hold it and move it, but cannot follow it.
2. `RawAddress`: an address with no type. It is plain data.
3. `unsafe { ... }`: code that can follow a raw pointer and make a reference from it. The signature around it states where the reference points, and the compiler believes it.
4. Inside its own type, a linear value can be taken apart. Its debt ends there, and each field is a value of its own.

| Operation | Promise of the author |
|---|---|
| `address.write(value)` | the memory is allocated and holds no value |
| `address.read()` | the memory holds a value. The call consumes the pointer and gives the `T`. |
| `address.asReference()`, `address.asMutableReference()` | the memory holds a value for as long as the signature says |
| `address.asRawAddress()` | none |
| `lease.release(location)` | the address came from this lease, and it is released once |

For a pointer that owns nothing: memory of somebody else takes a reference, such as `items: []T -> elements`. A pointer into the structure's own memory takes a `RawAddress` or an index, because a reference to it would lock the structure against itself.

## 4. Leases and memory

A **lease** is the duty to give memory back. It is not generic in `T`.

```matcha
item Lease = contract {
    item resize(self: &Satisfier, location: RawAddress, size: int): RawAddress ! OutOfMemory;
    item release(self: Satisfier, location: RawAddress): unit;
};

item HeapLease = opaque linear structure satisfies Lease { private pool: Pool; ... };
item ArenaLease[memory] = opaque moving structure satisfies Lease { private arena: *Arena -> memory; ... };

item Allocator<L: Lease> = contract {
    item allocate<T>(self: Satisfier, count: int): Memory<T, L> ! OutOfMemory;
};

item Memory<T, L: Lease> = moving structure {
    address: RawPointer<T>;
    lease: L;
};
```

1. `HeapLease` is linear. That gives "must be freed".
2. `ArenaLease` is moving, and its `release` does nothing. That gives "no free". It holds a reference to the arena. That gives "not after the arena".
3. `Memory<T, L>` is as strict as the stricter of `T` and `L`. Each container holds one `Memory` and inherits from it.
4. The arena handle is a small structure `ArenaAllocator[memory]` that satisfies `Allocator<ArenaLease[memory]>`. The `Arena` itself cannot name its own place.
5. A third allocator needs one new lease type. The containers and the compiler do not change.

## 5. Box

```matcha
item Box<T, L: Lease> = opaque moving structure {
    private memory: Memory<T, L>;

    item create(memory: Memory<T, L>, value: T): Box<T, L> = {
        unsafe {
            memory.address.write(value);
        }
        return .{ memory = memory };
    };

    item get(self: *Box<T, L>): *T -> self.* = {
        return unsafe { self.*.memory.address.asReference() };
    };

    item getMutable(self: &Box<T, L>): &T -> self.* = {
        return unsafe { self.*.memory.address.asMutableReference() };
    };

    item unbox(self: Box<T, L>): T = {
        val .{ memory } = self;
        val .{ address, lease } = memory;
        unsafe {
            val location = address.asRawAddress();
            val value = address.read();
            lease.release(location);
            return value;
        }
    };
};
```

```matcha
var heap_box = Box.create(try pool.allocate<Point>(1), Point { x = 1, y = 2 });
var arena_box = Box.create(try scratch.allocator().allocate<Point>(1), Point { x = 1, y = 2 });

free(scratch);                    // error: `arena_box` is still in use, and it holds a reference to `scratch`
arena_box.getMutable().*.x = 5;
// `arena_box` ends here without a free. `heap_box` does not: it must be consumed.
```

1. `create` takes finished memory, so it cannot fail. The caller allocates first.
2. `get` locks the box while its result is in use. Two `getMutable` calls conflict, because each needs `&box`.
3. `unbox` is written once. `L` is unknown in the body, so the body must call `release`.
4. `unbox` gives the `T` to the caller. A `Box<File, L>` therefore needs no special case: the caller holds a `File` and must close it.
5. References in `T` are in the type argument: `Box<*int -> x, L>` shows `x`.

## 6. List

```matcha
item List<T, L: Lease> = opaque moving structure {
    private memory: Memory<T, L>;
    private capacity: int;
    private length: int;

    item create(memory: Memory<T, L>, capacity: int): List<T, L> = ...;
    item reserve(self: &List<T, L>, count: int): unit ! OutOfMemory = ...;
    item appendWithinCapacity(self: &List<T, L>, value: T): unit = ...;
    item append<T: Discardable>(self: &List<T, L>, value: T): unit ! OutOfMemory = ...;
    item items(self: *List<T, L>): []T -> self.* = ...;
    item mutableItems(self: &List<T, L>): [&]T -> self.* = ...;
    item pop(self: &List<T, L>): ?T = ...;
    item free<T: Discardable>(self: List<T, L>): unit = ...;
    item drain(self: List<T, L>): Drain<T, L> = ...;
};
```

| | `HeapLease` | `ArenaLease` |
|---|---|---|
| `List<int, …>` | linear | moving |
| `List<File, …>` | linear | linear |

1. A `File` in an arena list is allowed. The list is linear because of `File`, and `drain` hands each file back.
2. `append` can fail, so it takes only a `T` that it may drop. For any other `T`: `reserve`, then `appendWithinCapacity`.
3. The compiler checks the author of `List` too. `free` takes the list apart and then holds a `RawPointer<T>`. Without `T: Discardable`, that pointer cannot be dropped, so the body is an error.

## 7. Functions that allocate

```matcha
item Tree<L: Lease> = moving structure {
    value: int;
    children: List<Tree<L>, L>;
};

item parse<L: Lease, A: Allocator<L>>(source: text, allocator: A): Tree<L> ! ParseError = ...;

val heap_tree = try parse(source, pool);                   // Tree<HeapLease>: must be consumed
val arena_tree = try parse(source, scratch.allocator());   // Tree<ArenaLease[scratch]>: ends without a free
```

1. The call infers `A` from the argument and `L` from `A`.
2. The place of the arena is inside the type argument. `Tree` needs no brackets of its own.
3. An associated type would reduce the two parameters to one: the contract says `type Lease;`, each allocator names its lease once, and the function is `parse<A: Allocator>(…): Tree<A.Lease>`. Rust and Swift have this feature. Contracts in Matcha do not have it yet.

## 8. No sign for a move

Decided on 2026-12-27: the sign `^` is dropped from parameters and from calls. The sketches in this document already leave it out. The other drafts still have it.

1. A parameter is `*T`, `&T` or `T`. For a type that is not plain, a bare `T` can only mean "the function takes it". The same holds for an unknown `T`.
2. At a call, `^x` changed nothing: it copied a plain value and moved any other value. A bare `x` does the same.
3. The sign was not complete. `val b = a;`, `return a;` and `Pair { first = a }` moved with no sign. So a reader could not trust "no `^` means no move".
4. Every borrow is marked with `*` or `&`. So a bare name already says "by value".
5. The three forms of a method are `self: *Self`, `self: &Self` and `self: Self`.

What a reader loses: at `consume(x)`, the reader cannot see whether `x` is alive afterwards. The type decides. The loss is a hint and not a guarantee, because the compiler reports every use after a move, and it demands an end for a linear value on every path.

Considered: `^x` on a plain value as "this is the last use of `x`". It would be a real choice, but it gives no speed and no safety. A plain value has no custom copy code, and a second use of it is harmless.

Still open after this decision:

1. **Closure captures.** `[^x]` is a real choice between "borrow `x`" and "take `x`". It keeps `^` as its only use, or it gets a word, as Rust has `move`.
2. **Function types.** `^() => unit` is the notation for a closure that can be called once. It needs a spelling.
3. **A draining loop.** `for ^entry in drain(^entries)` becomes `for entry in drain(entries)`, which looks like a normal loop.

## 9. Calls that take a whole value

Three cases of this section ran in the prototype on 2026-12-28, with a structure of two public fields in place of a box: a direct write to another field while a result is in use (accepted), a second call on the whole value (rejected), and one function that returns two write references under one name (accepted). The answers 2 and 3 for a box with two parts did not run.

**"The same data" is the default.** `-> self.*` says that a result points somewhere inside the value. The compiler treats two such results as possibly the same data. So `box.get()` counts like `*box`, and `box.getMutable()` counts like `&box`. Only "different data" needs a sign and a promise, and that sign is `new`.

**A call that takes the whole value conflicts with every reference into it.** The conflict comes from the argument, not from the result:

```matcha
val held = countOf(&depot);        // `&int -> stock.*.count`: locks only `depot.count`
depot.price = 5;                   // allowed: a direct path to another field
val name = originOfStock(&depot);  // error: the argument `&depot` covers `depot.count` too
held.* = 3;
```

1. The compiler checks a call against the signature only. A function with `stock: &Stock` may write every part of the stock, whatever its result names.
2. So a path in a result keeps the other fields free for direct access after the call. It does nothing for a second call on the whole value.
3. Two functions that each take the whole value can never both have a result in use.

**A box with two parts.** With private fields, the caller cannot name a part. There are three answers:

1. **One function returns both references:** `getBoth(self: &DualBox<T>): Pair<&T -> self.*, &T -> self.*>`. The signature names no field. Two write references from one call are always two places, because a body cannot hand out two writers to one place. In unsafe code, the author promises that.
2. **Two boxes in public fields:** `DualBox<A, B, L> = moving structure { first: Box<A, L>; second: Box<B, L>; }`. Then `dual.first.getMutable()` borrows only `dual.first`, and the two parts can be in use together. It needs no unsafe code.
3. **Named private parts,** such as `#1` and `#2`. This is only an idea. A name for the result is not enough, because of point 1 above. The function must also be limited to the part. One way with no extra syntax: a function may touch only the parts that its signature names. Rust has a proposal for the same problem, called view types.

## 10. Considered and dropped

1. **A marker for "contains a `T`":** an `owning` modifier with `own` fields, a fake field `holds value: T`, a built-in `OwnedPointer<T>`. The fact is needed, but it needs no syntax. It is the row for `RawPointer<T>` in section 1.
2. **An origin for owned memory:** `-> own`, or `&T` without an arrow. A reference without an arrow already means "a place that nobody can name" in a parameter. An owned pointer also differs from a reference in five rules: how it is made, what happens at the end of its holder, whether it contains the `T`, how a path steps through it, and whether a borrow can be stored in it.
3. **`^T` as a type for an owning pointer.** Not examined further. `^` was a parameter mode at that time. Section 8 drops that mode, so the sign is free again.
4. **`ArenaAllocation<T: Discardable>`,** an allocation type that is generic in `T`. It broke on functions that allocate. Such a function needs "the allocation type of this allocator, for any `T`", and its body is checked once, so it cannot know which `T` the arena accepts.
5. **The place decides the debt.** Each allocated value names its allocator as a place, and the type of that allocator decides whether a free is needed. For: no type parameter on containers, and plain functions over one `Allocator` contract. Against: a new rule that ties the debt to the owner behind a place, `free` needs the allocator as an argument, and a value that may be in two allocators has no correct `free`. This stays the main alternative to section 4.
6. **`Box` from hidden places of an owner,** as the arena in the prototype is built. It works for a box, but it ties the design to one feature of the prototype.
7. **From the conversation with ChatGPT:** a storage dimension in the type system, allocation handles in place of `new`, and dropping `moving`. `moving` stays: a write reference is moving, owns nothing, and can end silently.

## 11. Open

1. Nothing has run. The unsafe operations and the rule for `RawPointer<T>` are unchecked.
2. How `List<Tree<L>, L>` reads in a real program. The lease parameter is in every type that holds a container.
3. `appendWithinCapacity` on a full list: stop the program, or give the value back.
4. `Drain<T, L>` is linear itself. An early exit from the loop leaves elements in it.
5. `Memory<T, L>` does not know which of its slots hold a value. So giving back unused memory, and every check of "is this slot filled", is a promise of the author.
6. Nodes that point at each other in an arena. This design covers trees. A graph needs plain references into the arena, as `-> new arena.*` gives today. The two are not joined yet.
7. Closures and errors that hold a linear value.
8. Features that this needs: generic structures, a constraint on a method, contracts with a type parameter or an associated type.
9. **Do paths in results earn their place?** A path such as `-> stock.*.count` is a small gain over a lifetime. It helps only code that can see the fields: plain data, and the methods of the type itself. It stops at the border of an opaque type (section 9). The other choice is that a result names only an argument. The model then loses a little precision and several rules. Not decided.

## 12. Build order

The list of stages is in `compiler-plan.md`, section "Stages". This section gives the reasons for its order.

The compiler today has heap structures with identity, a garbage collector and no references. So the first stages are value semantics, references, the core of the checker, and signatures with places.

This design changes the heap stage. `Box` and `List` are library code, so they need generic structures, `linear`, the constraints and the unsafe layer before them. Before 2026-12-28, the plan had generics as the last stage.

The current plan, not yet decided: library `Box<T>` and `List<T>` for one allocator first, and the lease later.

1. It needs generic structures, `linear`, the rules of sections 1 and 2, and the unsafe layer. It needs no contracts.
2. The two target programs of `compiler-plan.md`, the JSON parser and 1BRC, need one allocator only. So the old path of the compiler can go at this point.
3. It is built in the shape of the final design: a `Memory<T>` layer with a pointer and the pool, "allocate first, then create", and `unbox`, `drain`, `reserve` and `appendWithinCapacity` as in sections 5 and 6.
4. The lease then arrives as one more type parameter. `Memory<T>` becomes `Memory<T, L>`, and the bodies stay the same.
5. It does not test a container that is not linear by itself, and it does not test "not after the arena". Both wait for the lease.

The alternatives were: generics, contracts and the lease first, which keeps the old path alive longer. Or a `List<T>` that is built into the compiler, which is thrown away later.
