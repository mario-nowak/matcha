item Settings = structure { limit: int; step: int; };
item Batch = moving structure { queue: &List<int>; rules: *Settings; };
item submit(work: &Batch, value: int): unit = {
    if ? {
        append(work.*.queue.*, value + work.*.rules.*.step);
    }
};
var jobs = List(1, 2);
var done = List(0);
var config = Settings { limit = 5, step = 1 };
var fallback = Settings { limit = 9, step = 2 };
var batch = Batch { queue = &jobs, rules = *config };
submit(&batch, 3);
if ? {
    batch.rules = *fallback;
}
submit(&batch, 4);
append(batch.queue.*, batch.rules.*.limit); // MARK: batch.rules
var moved = 0;
while ? {
    append(done, moved);
    moved = moved + 1;
}
val finished = items(done);
fallback.step = finished[0];
var count = moved;
if ? {
    count = count + 1;
}
submit(&batch, count);
config.limit = count;
append(jobs, count);
