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

    // Returns the page, from the cache or freshly loaded. The caller may change it.
    fn get_page(&mut self, key: i32) -> &mut Vec<i32> {
        self.clock += 1;
        for entry in self.entries.iter_mut() {
            if entry.key == key {
                entry.used_at = self.clock;
                self.hits += 1;
                return &mut entry.page;
            }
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
    let page = cache.get_page(1);
    page.push(5);
    let hits = cache.hits;
    page.push(hits);
    cache.get_page(2).push(6);
    cache.get_page(3).push(7);
    println!("{} {}", cache.entries.len(), cache.hits);
}
