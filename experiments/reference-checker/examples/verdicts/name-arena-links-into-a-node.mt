// Rejected: `nodes` stands for the arena too. So a node may point to a new cell, which ends with the arena.
item Node[nodes, names] = structure { name: *int -> names; next: Next[nodes, names]; };
item Next[nodes, names] = union { End: int, More: *Node[nodes, names] -> nodes };
item extend[nodes, names](node: &Node[nodes, names], arena: *Arena -> nodes, text: *int -> names): unit = {
    node.*.next = Next.More(create(*arena.*, Node { name = text, next = Next.End(0) }));
};
val text1 = 1;
var first = Node { name = *text1, next = Next.End(0) };
{
    val memory = Arena { used = 0 };
    extend(&first, *memory, *text1);
}
match first.next { End(e) => { } More(more) => { val copy = more.*.*.name.*; } }

// The arena. It is ordinary code, and the checker only sees the `new` place.
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
