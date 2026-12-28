struct Settings { limit: i32, step: i32 }
struct Batch<'a> { queue: &'a mut Vec<i32>, rules: &'a Settings }

fn submit(work: &mut Batch, value: i32) {
    if value < work.rules.limit {
        work.queue.push(value + work.rules.step);
    }
}

fn main() {
    let mut jobs = vec![1, 2];
    let mut done = vec![0];
    let mut config = Settings { limit: 5, step: 1 };
    let mut fallback = Settings { limit: 9, step: 2 };
    let mut batch = Batch { queue: &mut jobs, rules: &config };
    submit(&mut batch, 3);
    if batch.queue.len() > 2 {
        batch.rules = &fallback;
    }
    submit(&mut batch, 4);
    batch.queue.push(batch.rules.limit); // MARK: batch.rules
    let mut moved = 0;
    while moved < 3 {
        done.push(moved);
        moved += 1;
    }
    let finished = &done;
    fallback.step = finished[0];
    let mut count = moved;
    if count > fallback.limit {
        count += 1;
    }
    submit(&mut batch, count);
    config.limit = count;
    jobs.push(count);
}
