export item average(values: [0]i64): i64 = sum(values) / values.length;

item sum(values: [0]i64): i64 = {
    var total = 0;
    for value in values {
        total += value;
    }
    total
};
