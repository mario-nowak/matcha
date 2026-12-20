item findOrAppend(list: &List<int>, fresh: int): &int -> list.* = {
    var count = 0;
    for element in mutableItems(list.*) {
        if ? { return element; }
        count = count + 1;
    }
    append(list.*, fresh);
    val grown = mutableItems(list.*);
    return &grown[count];
};

var numbers = List(1, 5, 9);
val first = findOrAppend(&numbers, 20);
first.* = first.* + 100;
val second = findOrAppend(&numbers, 7);
second.* = second.* + 1;
append(numbers, 30);
var total = 0;
for seen in items(numbers) { total = total + seen.*; }
