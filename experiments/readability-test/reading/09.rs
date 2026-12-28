use std::cell::RefCell;
struct Arena { cells: RefCell<Vec<*mut u8>> }
impl Arena {
    fn alloc<T>(&self, value: T) -> &mut T {
        let cell = Box::into_raw(Box::new(value));
        self.cells.borrow_mut().push(cell.cast());
        unsafe { &mut *cell }
    }
}
struct Point { x: i32, y: i32 }
struct Segment<'a> { from: &'a Point, to: &'a Point }
fn midpoint<'a>(arena: &'a Arena, segment: &Segment) -> &'a mut Point {
    arena.alloc(Point { x: segment.from.x + segment.to.x, y: segment.from.y + segment.to.y })
}
fn main() {
    let pool = Arena { cells: RefCell::new(Vec::new()) };
    let mut start = Point { x: 0, y: 0 };
    let end = pool.alloc(Point { x: 8, y: 4 });
    let path = Segment { from: &start, to: end };
    let middle = midpoint(&pool, &path); // MARK: middle
    start.x = 2;
    end.x = 6;
    middle.y = 1;
    println!("{}", middle.x + end.x + start.x);
}
