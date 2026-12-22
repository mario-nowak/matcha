// Rejected: the same, when a function calls the closure.
item Cell = moving structure { data: *int; next: Rest; };
item Rest = moving union { End: int, More: &Cell };
item run(action: &() => unit): unit = { action(); };
var a = 1;
var b = 2;
var c = 3;
var three = Cell { data = *b, next = Rest.End(0) };
var two = Cell { data = *a, next = Rest.More(&three) };
var one = Cell { data = *c, next = Rest.More(&two) };
var mix = () => {
    match &one.next {
        End(stop) => { }
        More(second) => {
            match &second.*.*.next {
                End(stop2) => { }
                More(third) => { second.*.*.data = third.*.*.data; }
            }
        }
    }
};
run(&mix);
val seen = two.data;
b = 9;
val v = seen.*;
