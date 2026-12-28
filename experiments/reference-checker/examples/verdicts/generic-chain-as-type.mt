// Rejected: `T` is a node, and the copy still leads to the next one.
item Node[data, next] = structure { data: *int -> data; next: Link[data, next]; };
item Link[data, next] = union { End: int, Next: *Node[data, next] -> next };
item copy<T: Copyable>(given: *T): T = { return given.*; };
var a = 1;
var b = 2;
var two = Node { data = *b, next = Link.End(0) };
var one = Node { data = *a, next = Link.Next(*two) };
val same = copy(*one);
b = 3;
match same.next {
    End(stop) => { }
    Next(more) => { val v = more.*.*.data.*; }
}
