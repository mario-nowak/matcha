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
struct Tag<'a> { anchor: &'a Point, size: i32 }
fn attach<'a>(arena: &'a Arena, anchor: &'a Point, size: i32) -> &'a Tag<'a> {
    arena.alloc(Tag { anchor, size })
}
fn main() {
    let mut pool = Arena { cells: RefCell::new(Vec::new()) };
    let home = Point { x: 0, y: 0 };
    let mut shop = Point { x: 5, y: 5 };
    attach(&pool, &home, 1);
    let second = attach(&pool, &shop, 2); // MARK: second
    pool = Arena { cells: RefCell::new(Vec::new()) };
    println!("{}", second.anchor.x + second.size);
}
