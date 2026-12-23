// Accepted: a write reference is stored behind another one.
item Pair[left, right] = moving structure { left: &int -> left; right: &int -> right; };
item Holder[pair, left, right] = moving structure { pair: &Pair[left, right] -> pair; };
item point[pair, left](h0: &Holder[pair, left, left], target: &int -> left): unit = { h0.*.pair.*.left = target; };
var a = 1; var b = 2; var c = 3;
var pair = Pair { left = &a, right = &b };
var holder = Holder { pair = &pair };
point(&holder, &c);
pair.left.* = 5;
pair.right.* = 6;
pair.left.* = pair.right.*;
