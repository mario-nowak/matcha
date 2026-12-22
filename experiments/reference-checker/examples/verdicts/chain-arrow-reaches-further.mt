// Rejected: the arrow names the second node, but inside the function that place stands for the third node too.
item Cell = moving structure { data: *int; next: Rest; };
item Rest = moving union { End: int, More: &Cell };
item third(first: &Cell): *int -> first.*.next.More.*.data.* = {
    match &first.*.next {
        End(stop) => { }
        More(second) => {
            match &second.*.*.next {
                End(stop2) => { return second.*.*.data; }
                More(more) => { return more.*.*.data; }
            }
        }
    }
    return third(&first.*);
};
var a = 1;
var b = 2;
var c = 3;
var three = Cell { data = *b, next = Rest.End(0) };
var two = Cell { data = *a, next = Rest.More(&three) };
var one = Cell { data = *c, next = Rest.More(&two) };
val seen = third(&one);
b = 9;
val v = seen.*;
