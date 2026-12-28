item keepIfAbove(kept: &List<&int> -> value.*, value: &int, limit: *int): unit = {
    val bound = limit.*;
    if ? {
        append(kept.*, value);
    }
};
var low = 1;
var high = 5;
var threshold = 3;
var targets = List(&low);
keepIfAbove(&targets, &high, *threshold);
threshold = 10;
for target in mutableItems(targets) {
    target.*.* = target.*.* + 1;
}
val total = low + high;
