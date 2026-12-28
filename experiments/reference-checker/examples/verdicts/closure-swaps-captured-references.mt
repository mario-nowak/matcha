// Rejected: a closure cannot change where a captured reference points.
item Pair[f, g] = structure { f: *int -> f; g: *int -> g; };
var a = 1;
var b = 2;
var pair = Pair { f = *a, g = *b };
var copy = () => { pair.f = pair.g; };
copy();
val seen = pair.f;
b = 9;
val v = seen.*;
