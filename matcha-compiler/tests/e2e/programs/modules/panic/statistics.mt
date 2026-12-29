export item average(values: [0]int): int = sum(values) / values.length;

item sum(values: [0]int): int = {
    var total = 0;
    for value in values {
        total += value;
    }
    total
};
