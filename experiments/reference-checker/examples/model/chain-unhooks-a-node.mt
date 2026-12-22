// Rejected: the function unhooks a node, and its signature does not say so.
item Node = structure { data: *int; next: Link; };
item Link = union { End: int, Next: *Node };
item skip(first: &Node): unit = {
    match first.*.next {
        End(stop) => { }
        Next(second) => { first.*.next = second.*.*.next; }
    }
};
var a = 1;
var b = 2;
var c = 3;
var three = Node { data = *b, next = Link.End(0) };
var two = Node { data = *a, next = Link.Next(*three) };
var one = Node { data = *c, next = Link.Next(*two) };
skip(&one);
match one.next {
    End(stop3) => { }
    Next(now) => {
        val seen = now.*.*.data;
        b = 9;
        val v = seen.*;
    }
}
