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
var round = 0;
while ? {
    record(boost(round));
    round = round + 1;
}
val peak = boost(1);
append(scores, peak);
limit = limit + peak;
var spare = round + limit;
if ? {
    spare = spare + peak;
}
bonus = round;
while ? {
    spare = spare + 1;
}
record(spare);
val entries = items(log);
val newest = entries[0];
