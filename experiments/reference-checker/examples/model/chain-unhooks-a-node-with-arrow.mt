// Rejected: with an arrow, the function is fine, and the caller knows that the first node may point at the third one.
item Node = structure { data: *int; next: Link; };
item Link = union { End: int, Next: *Node };
item skip(first: &Node { next -> first.*.* }): unit = {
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
