// Rejected: `rename` also changes the comment of the next node, and the signature names only `name`.
item Node = moving structure { name: *int; comment: *int; next: Next; };
item Next = moving union { End: int, More: &Node };
item rename(node: &Node { name -> text.* }, text: *int): unit = {
    match &node.*.next { End(e) => { } More(m) => { m.*.*.comment = text; } }
};
var old = 1;
var fresh = 2;
var second = Node { name = *old, comment = *old, next = Next.End(0) };
var first = Node { name = *old, comment = *old, next = Next.More(&second) };
rename(&first, *fresh);
val c = second.comment;
fresh = 3;
val v = c.*;
