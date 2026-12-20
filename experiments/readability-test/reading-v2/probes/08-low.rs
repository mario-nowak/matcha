struct Point { x: i32, y: i32 }

fn main() {
    let mut low = Point { x: 1, y: 1 };
    let mut high = Point { x: 9, y: 9 };
    let mut origin = Point { x: 0, y: 0 };
    let mut total = 0;
    let mut bound = &low;
    if origin.y < high.y {
        bound = &high;
    }
    let clamp = |value: i32| {
        if value > bound.x {
            return bound.x;
        }
        value
    }; // MARK: clamp
    low = Point { x: 9, y: 9 };
    println!("{}", clamp(1));
}
