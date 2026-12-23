// Rejected: the caller reaches the same node a second time through the chain.
item Cell[data, more] = moving structure { data: *int -> data; next: Rest[data, more]; };
item Rest[data, more] = moving union { End: int, More: &Cell[data, more] -> more };
item last[data](first: &Cell[data, data]): &Cell -> data = {
    match &first.*.next {
        End(stop) => { }
        More(second) => {
            match &second.*.*.next {
                End(stop2) => { }
                More(third) => { return &third.*.*; }
            }
        }
    }
    return last(&first.*);
};
var a = 1;
var b = 2;
var c = 3;
var d = 4;
var e = 5;
var three = Cell { data = *b, next = Rest.End(0) };
var two = Cell { data = *a, next = Rest.More(&three) };
var one = Cell { data = *c, next = Rest.More(&two) };
val got = last(&one);
match &one.next {
    End(stop3) => { }
    More(again) => {
        match &again.*.*.next {
            End(stop4) => { }
            More(again2) => {
                again2.*.*.data = *d;
                got.*.data = *e;
            }
        }
    }
}
