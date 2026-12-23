fn main() {
    let mut scores = vec![3, 8, 5];
    let mut bonus = 2;
    let mut log = vec![0];
    let mut limit = 4;
    let mut record = |value: i32| {
        if value > bonus {
            log.push(value + bonus);
        }
    };
    let view = &scores[..];
    record(view[0]);
    let best = &view[1];
    let boost = |factor: i32| *best + factor + limit; // MARK: boost
    let mut round = 0;
    while round < 3 {
        record(boost(round));
        round += 1;
    }
    let peak = boost(1);
    scores.push(peak);
    limit += peak;
    let mut spare = round + limit;
    if spare > 10 {
        spare += peak;
    }
    bonus = round;
    while spare < 20 {
        spare += 1;
    }
    record(spare);
    println!("{}", log[0]);
}
