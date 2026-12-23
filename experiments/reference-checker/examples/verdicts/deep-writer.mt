// Accepted: a write reference is stored behind another one.
item Pair = moving structure { left: &int; right: &int; };
item Holder = moving structure { pair: &Pair; };
item point(h0: &Holder -> target.*, target: &int): unit = { h0.*.pair.*.left = target; };
var a = 1; var b = 2; var c = 3;
var pair = Pair { left = &a, right = &b };
var holder = Holder { pair = &pair };
point(&holder, &c);
pair.left.* = 5;
pair.right.* = 6;
pair.left.* = pair.right.*;
