struct Entry(Movable):
    var key: Int
    var page: List[Int]
    var used_at: Int

    def __init__(out self, key: Int, var page: List[Int], used_at: Int):
        self.key = key
        self.page = page^
        self.used_at = used_at

def load_page(key: Int) -> List[Int]:
    return [key]

struct Cache:
    var entries: List[Entry]
    var capacity: Int
    var clock: Int
    var hits: Int

    def __init__(out self, capacity: Int):
        self.entries = []
        self.capacity = capacity
        self.clock = 0
        self.hits = 0

    def evict_oldest(mut self):
        var oldest = 0
        for index in range(len(self.entries)):
            if self.entries[index].used_at < self.entries[oldest].used_at:
                oldest = index
        _ = self.entries.pop(oldest)

    # Returns the page, from the cache or freshly loaded. The caller may change it.
    def get_page(mut self, key: Int) -> ref[self.entries[0].page] List[Int]:
        self.clock += 1
        for index in range(len(self.entries)):
            ref entry = self.entries[index]
            if entry.key == key:
                entry.used_at = self.clock
                self.hits += 1
                return entry.page
        if len(self.entries) == self.capacity:
            self.evict_oldest()
        self.entries.append(Entry(key, load_page(key), self.clock))
        return self.entries[len(self.entries) - 1].page

def main():
    var cache = Cache(capacity=2)
    ref page = cache.get_page(1)
    page.append(5)
    var hits = cache.hits
    page.append(hits)
    cache.get_page(2).append(6)
    cache.get_page(3).append(7)
    print(len(cache.entries), cache.hits)
