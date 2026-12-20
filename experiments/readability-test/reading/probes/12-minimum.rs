struct Point { x: i32, y: i32 }
enum Reading { Exact(i32), Range(Point) }

fn low_of<'a>(reading: &'a Reading, floor: &'a i32) -> &'a i32 {
    match reading {
        Reading::Exact(value) => value,
        Reading::Range(range) => if range.x < *floor { floor } else { &range.x },
    }
}

fn main() {
    let mut sensor = Reading::Range(Point { x: 2, y: 9 });
    let mut minimum = 0;
    let mut backup = 4;
    let low = low_of(&sensor, &minimum); // MARK: low
    minimum = 9;
    println!("{}", *low);
}
