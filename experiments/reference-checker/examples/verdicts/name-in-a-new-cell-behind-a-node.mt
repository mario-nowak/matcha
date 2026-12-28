// Rejected: the function puts a node into the arena, and its name points to `text2`. The caller reaches it through `first`.
item Node[nodes, names] = structure { name: *int -> names; next: Next[nodes, names]; };
item Next[nodes, names] = union { End: int, More: *Node[nodes, names] -> nodes };
item extend[nodes, names](node: &Node[nodes, names], arena: *Arena -> nodes, text: *int -> names): unit = {
    node.*.next = Next.More(create(*arena.*, Node { name = text, next = Next.End(0) }));
};
val text1 = 1;
var text2 = 2;
val memory = Arena { used = 0 };
var first = Node { name = *text1, next = Next.End(0) };
extend(&first, *memory, *text2);
match first.next { End(e) => { } More(more) => { val name = more.*.*.name; text2 = 5; val copy = name.*; } }

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
