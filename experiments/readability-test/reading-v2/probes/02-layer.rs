struct Point { x: i32, y: i32 }
struct Label<'a> { anchor: &'a Point, size: i32 }
struct Layer<'a> { top: &'a Label<'a>, bottom: &'a Label<'a> }

fn widest(stack: &Layer) -> i32 {
    let mut size = stack.top.size;
    if stack.bottom.size > size {
        size = stack.bottom.size;
    }
    size
}

fn main() {
    let mut home = Point { x: 1, y: 1 };
    let shop = Point { x: 5, y: 2 };
    let mut park = Point { x: 3, y: 8 };
    let home_label = Label { anchor: &home, size: 2 };
    let shop_label = Label { anchor: &shop, size: 3 };
    let mut layer = Layer { top: &home_label, bottom: &shop_label };
    let view = &layer;
    let corner = view.top.anchor; // MARK: corner
    layer = Layer { top: &shop_label, bottom: &shop_label };
    println!("{}", corner.x);
}
