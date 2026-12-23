// Accepted: both references have the same name, so the call may swap them. But it cannot make two ways to one place.
item Pair[numbers] = moving structure { left: &int -> numbers; right: &int -> numbers; };
item touch(given: &Pair): unit = { given.*.left.* = 1; };
var a = 1;
var b = 2;
var pair = Pair { left = &a, right = &b };
touch(&pair);
val left = &pair.left.*;
pair.right.* = 3;
left.* = 4;
