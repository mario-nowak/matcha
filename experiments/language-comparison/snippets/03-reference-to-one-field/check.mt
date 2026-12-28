item Stock = structure { count: int; total: int; };
item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };
var depot = Stock { count = 1, total = 2 };
val held = countOf(&depot);
depot.total = 5;
held.* = 3;
