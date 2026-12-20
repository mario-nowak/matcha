var scores = List(3, 8, 5);
var bonus = 2;
var log = List(0);
var limit = 4;
var record = (value: int) => {
    if ? {
        append(log, value + bonus);
    }
};
val view = items(scores);
record(view[0]);
val best = *view[1];
val boost = (factor: int) => best.* + factor + limit; // MARK: boost
append(scores, 9);
val probeUse = boost(1);
