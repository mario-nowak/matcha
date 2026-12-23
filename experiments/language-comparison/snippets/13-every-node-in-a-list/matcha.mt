item Node[names, comments] = moving structure {
    name: *int -> names;
    comment: *int -> comments;
    next: Next[names, comments];
};
item Next[names, comments] = moving union { End, More: Box<Node[names, comments]> };

item rename[names, comments](node: &Node[names, comments], text: *int -> names): unit = {
    node.*.name = text;
    match &node.*.next {
        End => {}
        More(more) => rename(more.*.getMutable(), text),
    }
};

val old = 1;
var fresh = 2;
val second = Node { name = *old, comment = *old, next = Next.End };
var first = Node { name = *old, comment = *old, next = Next.More(try Box(second, allocator)) };
rename(&first, *fresh);
val comment = first.comment;
free(^first);
fresh = 3;
val copy = comment.*;
