// Support code for task 5: a value that counts how many instances are alive on the current thread.
// The writer's code uses only `Tracked::new(value)` and `tracked.value()`. The test uses `Tracked::live()`.
pub struct Tracked {
    value: i32,
}

thread_local! {
    static LIVE_COUNT: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}

impl Tracked {
    pub fn new(value: i32) -> Tracked {
        LIVE_COUNT.with(|count| count.set(count.get() + 1));
        Tracked { value }
    }

    pub fn value(&self) -> i32 {
        self.value
    }

    pub fn live() -> usize {
        LIVE_COUNT.with(|count| count.get())
    }
}

impl Drop for Tracked {
    fn drop(&mut self) {
        LIVE_COUNT.with(|count| count.set(count.get() - 1));
    }
}
