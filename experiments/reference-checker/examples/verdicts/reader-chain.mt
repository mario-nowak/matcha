// Accepted: `cut` changes only the first node. The node behind it is behind a read reference.
item Node[place] = structure { value: int; next: Next[place]; };
item Next[place] = union { End: int, More: *Node[place] -> place };
item cut(n: &Node): unit = { n.*.next = Next.End(0); n.*.value = 9; };
val tail = Node { value = 1, next = Next.End(0) };
var head = Node { value = 2, next = Next.More(*tail) };
var seen = *tail.value;
match head.next { End(e) => { } More(m) => { seen = *m.*.*.value; } }
cut(&head);
val v = seen.*;
