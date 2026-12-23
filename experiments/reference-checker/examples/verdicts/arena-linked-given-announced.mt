// Rejected: the new cell leads to the old one, and that leads to `a`.
item Node[data, more] = structure { data: *int -> data; next: Next[data, more]; };
item Next[data, more] = union { End: int, More: *Node[data, more] -> more };
item push[place](cells: &Arena -> place, rest: *Node[place, place] -> place, data: *int -> place): *Node[place, place] -> cells.* = { return create(*cells.*, Node { data = data, next = Next.More(rest) }); };
var other = Arena { used = 0 };
var arena = Arena { used = 0 };
var a = 1;
var b = 2;
val one = create(*other, Node { data = *a, next = Next.End(0) });
val two = push(&arena, one, *b);
a = 5;
match two.*.next { End(stop) => { } More(more) => { val v = more.*.*.data.*; } }

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
