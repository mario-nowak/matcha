// Rejected: the new cell keeps a reference to `data`, and the signature does not say so.
item Node = structure { data: *int; next: Next; };
item Next = union { End: int, More: *Node };
item push(cells: *Arena, rest: *Node, data: *int): *Node -> cells.* = { return create(*cells.*, Node { data = data, next = Next.More(rest) }); };
val arena = Arena { used = 0 };
var a = 1;
var b = 2;
val one = create(*arena, Node { data = *a, next = Next.End(0) });
val two = push(*arena, one, *b);
b = 5;
val v = two.*.data.*;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
