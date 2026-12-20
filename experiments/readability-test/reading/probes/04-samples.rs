struct Point { x: i32, y: i32 }
struct Extremes<'a> { lowest: &'a Point, highest: &'a Point }

fn main() {
    let mut samples = vec![Point { x: 1, y: 4 }, Point { x: 2, y: 9 }, Point { x: 3, y: 1 }];
    let mut archive = vec![Point { x: 0, y: 0 }];
    let mut range = Extremes { lowest: &samples[0], highest: &samples[0] };
    for sample in &samples[1..] {
        if sample.y < range.lowest.y {
            range.lowest = sample;
        }
        if sample.y > range.highest.y {
            range.highest = sample;
        }
    }
    let total = range.highest.y + range.lowest.y; // MARK: range.highest
    samples.push(Point { x: 9, y: 9 });
    println!("{}", range.highest.x);
}
