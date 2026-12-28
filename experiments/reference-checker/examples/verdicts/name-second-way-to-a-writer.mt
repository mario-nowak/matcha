// Rejected: the function makes `left` a second way to the target of `right`. The caller can still write that place through `right`.
item Pair[numbers] = moving structure { left: &int -> numbers; right: &int -> numbers; };
item link(given: &Pair): unit = { given.*.left = &given.*.right.*; };
var a = 1;
var b = 2;
var pair = Pair { left = &a, right = &b };
link(&pair);
val left = &pair.left.*;
pair.right.* = 3;
left.* = 4;
