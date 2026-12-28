// A stand-in for the crate `bumpalo`, with the same signatures. It is here so that the examples compile without a download.
use std::cell::RefCell;

pub struct Bump {
    blocks: RefCell<Vec<Box<dyn std::any::Any>>>,
}

impl Bump {
    pub fn new() -> Self {
        Bump { blocks: RefCell::new(Vec::new()) }
    }

    pub fn alloc<T>(&self, value: T) -> &mut T {
        let place = Box::into_raw(Box::new(value));
        let _ = &self.blocks;
        unsafe { &mut *place }
    }
}

impl Drop for Bump {
    fn drop(&mut self) {}
}
