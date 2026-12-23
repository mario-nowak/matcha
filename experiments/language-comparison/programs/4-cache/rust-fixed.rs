struct Entry { key: i32, page: Vec<i32>, used_at: usize }

struct Cache { entries: Vec<Entry>, capacity: usize, clock: usize, hits: i32 }

fn load_page(key: i32) -> Vec<i32> {
    vec![key]
}

impl Cache {
    fn evict_oldest(&mut self) {
        let oldest = (0..self.entries.len()).min_by_key(|&index| self.entries[index].used_at);
        if let Some(oldest) = oldest { self.entries.remove(oldest); }
    }

    // Finds the index first, because a reference from the loop would lock the list until the end of the function.
    fn get_page(&mut self, key: i32) -> &mut Vec<i32> {
        self.clock += 1;
        if let Some(index) = self.entries.iter().position(|entry| entry.key == key) {
            self.hits += 1;
            self.entries[index].used_at = self.clock;
            return &mut self.entries[index].page;
        }
        if self.entries.len() == self.capacity {
            self.evict_oldest();
        }
        self.entries.push(Entry { key, page: load_page(key), used_at: self.clock });
        &mut self.entries.last_mut().unwrap().page
    }
}

fn main() {
    let mut cache = Cache { entries: Vec::new(), capacity: 2, clock: 0, hits: 0 };
    cache.get_page(1).push(5);
    let hits = cache.hits;
    cache.get_page(1).push(hits);
    cache.get_page(2).push(6);
    cache.get_page(3).push(7);
    println!("{} {}", cache.entries.len(), cache.hits);
}
