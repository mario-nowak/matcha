// Rejected: a cell in the long-lived arena points into the short-lived one.
item Link = structure { target: *int; };
item cross(from: *Arena, to: &Arena -> from.*): *Link -> to.* = { val c = create(from.*, 1); return create(to.*, Link { target = c }); };
var keep = Arena();
val zero = 0;
val none = Link { target = *zero };
var seen = *none;
{ val short = Arena(); seen = cross(*short, &keep); }
val v = seen.*.target.*;
