// Rejected: a function hangs a cell into a node, and the arena ends before the node.
item Num[place] = structure { n: int; next: Next[place]; };
item Next[place] = union { End: int, More: *Num[place] -> place };
item relink[place](node: &Num[place], cells: *Arena -> place): unit = {
    node.*.next = Next.More(create(*cells.*, Num { n = 3, next = Next.End(0) }));
};
var first = Num { n = 0, next = Next.End(0) };
{
    val arena = Arena { used = 0 };
    relink(&first, *arena);
}
match first.next {
    End(stop) => { }
    More(more) => { val v = more.*.*.n; }
}

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
