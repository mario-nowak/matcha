// Rejected: the new cell keeps a reference to `data`, and the signature does not say so.
item Node = structure { data: *int; next: Next; };
item Next = union { End: int, More: *Node };
item push(cells: *Arena, rest: *Node, data: *int): *Node -> cells.* = { return create(cells.*, Node { data = data, next = Next.More(rest) }); };
val arena = Arena();
var a = 1;
var b = 2;
val one = create(arena, Node { data = *a, next = Next.End(0) });
val two = push(*arena, one, *b);
b = 5;
val v = two.*.data.*;
