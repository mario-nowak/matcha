// Accepted: a recursive function builds a chain of cells.
item Num[place] = structure { n: int; next: Next[place]; };
item Next[place] = union { End: int, More: *Num[place] -> place };
item build(cells: *Arena, n: int): *Num[new cells.*] -> new cells.* = {
    if ? { return create(*cells.*, Num { n = n, next = Next.End(0) }); }
    return create(*cells.*, Num { n = n, next = Next.More(build(cells, n)) });
};
val arena = Arena { used = 0 };
val head = build(*arena, 3);
val v = head.*.n;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
