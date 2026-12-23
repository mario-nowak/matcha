// Rejected: `rename` also changes the comment of the next node, and the signature names only `name`.
item Node[name, comment, more] = moving structure { name: *int -> name; comment: *int -> comment; next: Next[name, comment, more]; };
item Next[name, comment, more] = moving union { End: int, More: &Node[name, comment, more] -> more };
item rename[name, comment, more](node: &Node[name, comment, more], text: *int -> name): unit = {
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
