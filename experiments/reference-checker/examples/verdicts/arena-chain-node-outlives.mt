// Rejected: a function linked two cells. The second one ends with the arena too.
item Num[place] = structure { n: int; next: Next[place]; };
item Next[place] = union { End: int, More: *Num[place] -> place };
item build(cells: *Arena): *Num[new cells.*] -> new cells.* = {
    val last = create(*cells.*, Num { n = 1, next = Next.End(0) });
    return create(*cells.*, Num { n = 2, next = Next.More(last) });
};
val zero = Num { n = 0, next = Next.End(0) };
var seen = *zero;
{
    val arena = Arena { used = 0 };
    val head = build(*arena);
    match head.*.next { End(stop) => { } More(more) => { seen = more.*; } }
}
val v = seen.*.n;

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
