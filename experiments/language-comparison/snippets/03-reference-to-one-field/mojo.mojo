@fieldwise_init
struct Stock:
    var count: Int
    var total: Int

def count_of(mut stock: Stock) -> ref[stock.count] Int:
    return stock.count

def main():
    var depot = Stock(1, 2)
    ref held = count_of(depot)
    depot.total = 5
    held = 3
    print(depot.count, depot.total)
