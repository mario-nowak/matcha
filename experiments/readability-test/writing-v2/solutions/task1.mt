item findOrAppend(values: &List<int>, fresh: int): &int -> values.* = {
    var length = 0;
    for value in mutableItems(values.*) {
        if ? {
            return value;
        }
        length = length + 1;
    }
    append(values.*, fresh);
    val grown = mutableItems(values.*);
    return &grown[length];
};
var numbers = List(1, 5, 9);
val found = findOrAppend(&numbers, 20);
found.* = found.* + 100;
val added = findOrAppend(&numbers, 7);
added.* = added.* + 1;
append(numbers, 30);
val view = items(numbers);
val a = view[0];
val b = view[1];
val c = view[2];
val d = view[3];
val e = view[4];
val f = view[5];
