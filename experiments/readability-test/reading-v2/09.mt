item Stock = moving structure { counts: List<int>; total: int; };
item reserve(stock: &Stock, amount: int): &int -> stock.*.counts = {
    append(stock.*.counts, amount);
    stock.*.total = stock.*.total + amount;
    val slots = mutableItems(stock.*.counts);
    return &slots[0];
};
item restock(shelf: &Stock, extra: int): unit = {
    for count in mutableItems(shelf.*.counts) {
        count.* = count.* + extra;
    }
    shelf.*.total = shelf.*.total + extra;
};
var depot = Stock { counts = List(4, 2), total = 6 };
var spare = Stock { counts = List(1), total = 1 };
val keeper = &depot;
restock(&keeper.*, 1);
val held = reserve(&keeper.*, 3); // MARK: held
held.* = held.* + 1;
val other = reserve(&spare, 2);
other.* = held.* + other.*;
var tally = other.*;
while ? {
    tally = tally + spare.total;
}
restock(&spare, tally);
keeper.*.total = tally;
if ? {
    held.* = tally;
}
restock(keeper, 0);
