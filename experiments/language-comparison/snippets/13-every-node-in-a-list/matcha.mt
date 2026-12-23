item Node = moving structure { name: *int; comment: *int; next: Next; };
item Next = moving union { End, More: Box<Node> };

item rename(node: &Node { Node.name -> text.* }, text: *int): unit = {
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
defer free(^first);
rename(&first, *fresh);
val comment = first.comment;
fresh = 3;
val copy = comment.*;
