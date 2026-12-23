item Node = moving structure { name: *int; next: Next; };
item Next = moving union { End: int, More: Box<Node> };
item setName(node: &Node { name -> text.* }, text: *int): unit = { node.*.name = text; };
item nextName(from: *Node, fallback: *int): *int -> from.*.next.More.*.name.*, fallback.* = {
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
