// Accepted: names and comments have a place each. So the comment does not point to `fresh`.
item Node[names, comments] = moving structure { name: *int -> names; comment: *int -> comments; next: Next[names, comments]; };
item Next[names, comments] = moving union { End: int, More: Box<Node[names, comments]> };
item rename[names, comments](node: &Node[names, comments], text: *int -> names): unit = {
    node.*.name = text;
    match &node.*.next { End(e) => { } More(more) => { rename(&more.*.*, text); } }
};
val old = 1;
var fresh = 2;
val second = Node { name = *old, comment = *old, next = Next.End(0) };
var first = Node { name = *old, comment = *old, next = Next.More(Box(second)) };
rename(&first, *fresh);
val comment = first.comment;
fresh = 3;
val copy = comment.*;
