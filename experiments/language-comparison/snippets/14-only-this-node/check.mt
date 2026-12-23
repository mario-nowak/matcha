item Node[names] = moving structure { name: *int -> names; next: Next[names]; };
item Next[names] = moving union { End: int, More: Box<Node[names]> };
item setName[names](node: &Node[names], text: *int -> names): unit = { node.*.name = text; };
item nextName[names](from: *Node[names], fallback: *int -> names): *int -> names = {
    match from.*.next { End(end) => { } More(more) => { return more.*.*.name; } }
    return fallback;
};
val old = 1;
var fresh = 2;
val second = Node { name = *old, next = Next.End(0) };
var first = Node { name = *old, next = Next.More(Box(second)) };
setName(&first, *fresh);
val name = nextName(*first, *old);
fresh = 3;
val copy = name.*;
