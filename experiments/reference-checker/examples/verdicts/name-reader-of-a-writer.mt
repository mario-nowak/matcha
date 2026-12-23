// Rejected: the function points a read reference at a place that the caller can still write.
item Both[numbers] = moving structure { writer: &int -> numbers; reader: *int -> numbers; };
item link(given: &Both): unit = { given.*.reader = *given.*.writer.*; };
var a = 1;
var b = 2;
var both = Both { writer = &a, reader = *b };
link(&both);
val seen = *both.reader.*;
both.writer.* = 3;
val copy = seen.*;
