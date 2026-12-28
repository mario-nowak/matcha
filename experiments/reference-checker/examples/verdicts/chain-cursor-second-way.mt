// Rejected: a cursor walks along the chain, and then the first node is used around it.
item Cell[data, more] = moving structure { data: *int -> data; next: Rest[data, more]; };
item Rest[data, more] = moving union { End: int, More: &Cell[data, more] -> more };
var a = 1;
var b = 2;
var c = 3;
var d = 4;
var e = 5;
var three = Cell { data = *b, next = Rest.End(0) };
var two = Cell { data = *a, next = Rest.More(&three) };
var one = Cell { data = *c, next = Rest.More(&two) };
var cursor = &one;
while ? {
    match &cursor.*.next {
        End(stop) => { }
        More(more) => { cursor = &more.*.*; }
    }
}
match &one.next {
    End(stop2) => { }
    More(second) => { second.*.*.data = *c; }
}
cursor.*.data = *e;
