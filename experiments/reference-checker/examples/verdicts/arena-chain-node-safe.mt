// Accepted: two calls make cells that have nothing to do with each other.
item Num = structure { n: int; next: Next; };
item Next = union { End: int, More: *Num };
item build(cells: *Arena): *Num -> new cells.* = {
    val last = create(*cells.*, Num { n = 1, next = Next.End(0) });
    return create(*cells.*, Num { n = 2, next = Next.More(last) });
};
val arena = Arena { used = 0 };
val head = build(*arena);
val other = build(*arena);
match head.*.next { End(stop) => { } More(more) => { val v = more.*.*.n + other.*.n; } }

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
