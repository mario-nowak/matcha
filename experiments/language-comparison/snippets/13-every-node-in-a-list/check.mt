item Node = moving structure { name: *int; comment: *int; next: Next; };
item Next = moving union { End: int, More: Box<Node> };
item rename(node: &Node { name -> text.* }, text: *int): unit = {
    node.*.name = text;
    match &node.*.next { End(end) => { } More(more) => { rename(&more.*.*, text); } }
};
val old = 1;
var fresh = 2;
val second = Node { name = *old, comment = *old, next = Next.End(0) };
var first = Node { name = *old, comment = *old, next = Next.More(Box(second)) };
rename(&first, *fresh);
val comment = first.comment;
fresh = 3;
val copy = comment.*;
