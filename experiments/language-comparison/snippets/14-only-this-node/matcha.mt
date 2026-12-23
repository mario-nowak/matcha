item setName(node: &Node { name -> text.* }, text: *int): unit = {
    node.*.name = text;
};

item nextName(node: *Node, fallback: *int): *int -> node.*.next.More.*.name.*, fallback.* = match node.*.next {
    End => fallback,
    More(more) => more.*.get().*.name,
};

setName(&first, *fresh);
val name = nextName(*first, *old);
fresh = 3;
val copy = name.*;
