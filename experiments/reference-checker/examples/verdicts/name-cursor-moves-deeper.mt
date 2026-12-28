// Rejected: a function moves a cursor to the next node, which is a part of the first one. The caller must count on that.
item Node = moving structure { value: int; next: Next; };
item Next = moving union { End: int, More: Box<Node> };
item advance(cursor: &*Node): unit = { match cursor.*.*.next { End(e) => { } More(more) => { cursor.* = *more.*.*; } } };
val second = Node { value = 2, next = Next.End(0) };
var first = Node { value = 1, next = Next.More(Box(second)) };
var place = *first;
advance(&place);
val held = *place.*.value;
first.next = Next.End(0);
val copy = held.*;
