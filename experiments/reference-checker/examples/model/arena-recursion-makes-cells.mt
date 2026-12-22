// Accepted: a recursive function builds a chain of cells.
item Num = structure { n: int; next: Next; };
item Next = union { End: int, More: *Num };
item build(cells: *Arena, n: int): *Num -> new cells.* = {
    if ? { return create(cells.*, Num { n = n, next = Next.End(0) }); }
    return create(cells.*, Num { n = n, next = Next.More(build(cells, n)) });
};
val arena = Arena();
val head = build(*arena, 3);
val v = head.*.n;
