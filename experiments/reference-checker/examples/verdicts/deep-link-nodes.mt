// Accepted: a function links nodes one by one.
item Node[place] = moving structure { value: int; next: Next[place]; };
item Next[place] = moving union { End: int, More: &Node[place] -> place };
item setNext[place](node: &Node[place], after: &Node[place] -> place): unit = { node.*.next = Next.More(after); };
var third = Node { value = 3, next = Next.End(0) };
var second = Node { value = 2, next = Next.End(0) };
var first = Node { value = 1, next = Next.End(0) };
setNext(&second, &third);
setNext(&first, &second);
first.value = 5;
match &first.next { End(e) => { } More(m) => { m.*.*.value = 7; } }
