item Node[names] = moving structure { name: *int -> names; next: Next[names]; };
item Next[names] = moving union { End, More: Box<Node[names]> };

item setName[names](node: &Node[names], text: *int -> names): unit = {
    node.*.name = text;
};

item nextName[names](node: *Node[names], fallback: *int -> names): *int -> names = match node.*.next {
    End => fallback,
    More(more) => more.*.get().*.name,
};

val old = 1;
var fresh = 2;
val second = Node { name = *old, next = Next.End };
var first = Node { name = *old, next = Next.More(try Box(second, allocator)) };
setName(&first, *fresh);
val name = nextName(*first, *old);
free(^first);
fresh = 3;
val copy = name.*;
