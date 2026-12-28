// Support code for task 3: a minimal arena, like the `bumpalo` crate, so the task needs no crate.
// The writer's code uses only `Arena::new()` and `arena.alloc(value)`.
// `alloc` moves `value` into the arena and gives a write reference to it that lives as long as the arena.
// Values must be `Copy`, so they own nothing and need no destructor. All memory is freed when the arena is dropped.
pub struct Arena {
    cells: std::cell::RefCell<Vec<(*mut u8, unsafe fn(*mut u8))>>,
}

impl Arena {
    pub fn new() -> Arena {
        Arena { cells: std::cell::RefCell::new(Vec::new()) }
    }

    pub fn alloc<T: Copy>(&self, value: T) -> &mut T {
        unsafe fn free_cell<T>(cell: *mut u8) {
            drop(unsafe { Box::from_raw(cell as *mut T) });
        }
        let cell = Box::into_raw(Box::new(value));
        self.cells.borrow_mut().push((cell as *mut u8, free_cell::<T>));
        // Safety: the cell lives on the heap until the arena is dropped, and `&self` keeps the arena alive.
        // Every call makes a new cell, so two results never overlap.
        unsafe { &mut *cell }
    }
}

impl Drop for Arena {
    fn drop(&mut self) {
        for (cell, free_cell) in self.cells.get_mut().drain(..) {
            // Safety: each cell came from `Box::into_raw` with the type that `free_cell` was made for.
            unsafe { free_cell(cell) };
        }
    }
}
