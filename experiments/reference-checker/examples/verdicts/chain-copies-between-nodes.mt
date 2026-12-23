// Rejected: a function copies a reference from the third node to the second one. For the function, both are one place.
item Cell[data, more] = moving structure { data: *int -> data; next: Rest[data, more]; };
item Rest[data, more] = moving union { End: int, More: &Cell[data, more] -> more };
item copyDown(first: &Cell): unit = {
    match &first.*.next {
        End(stop) => { }
        More(second) => {
            match &second.*.*.next {
                End(stop2) => { }
                More(third) => { second.*.*.data = third.*.*.data; }
            }
        }
    }
};
var a = 1;
var b = 2;
var c = 3;
var three = Cell { data = *b, next = Rest.End(0) };
var two = Cell { data = *a, next = Rest.More(&three) };
var one = Cell { data = *c, next = Rest.More(&two) };
copyDown(&one);
val seen = two.data;
b = 9;
val v = seen.*;
