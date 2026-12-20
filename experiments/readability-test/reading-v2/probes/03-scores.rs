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
    scores.push(9);
    println!("{}", boost(1));
}
