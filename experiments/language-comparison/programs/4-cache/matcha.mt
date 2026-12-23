item Entry = moving structure { key: int; page: List<int>; usedAt: int; };
item Cache = moving structure { entries: List<Entry>; capacity: int; clock: int; hits: int; allocator: Allocator; };

item evictOldest(self: &Cache): unit = {
    var oldest = 0;
    var index = 0;
    val entries = self.*.entries.items();
    while index < entries.length : index += 1 {
        if entries[index].usedAt < entries[oldest].usedAt { oldest = index; }
    }
    free(^self.*.entries.remove(oldest));
};

// Returns the page, from the cache or freshly loaded. The caller may change it.
item getPage(self: &Cache, key: int): &List<int> -> self.*.entries.* ! OutOfMemory = {
    self.*.clock += 1;
    for entry in self.*.entries.mutableItems() {
        if entry.*.key == key {
            entry.*.usedAt = self.*.clock;
            self.*.hits += 1;
            return &entry.*.page;
        }
    }
    if self.*.entries.length() == self.*.capacity {
        self.*.evictOldest();
    }
    val page = try loadPage(key, self.*.allocator);
    try self.*.entries.append(^Entry { key = key, page = page, usedAt = self.*.clock });
    return &self.*.entries.last().*.page;
};

item main(allocator: Allocator): unit ! OutOfMemory = {
    var cache = Cache { entries = List<Entry>.empty(allocator), capacity = 2, clock = 0, hits = 0, allocator = allocator };
    defer free(^cache);
    val page = try cache.getPage(1);
    try page.*.append(5);
    val hits = cache.hits;           // `page` is still in use. It points into `entries`, so `hits` is free.
    try page.*.append(hits);
    try (try cache.getPage(2)).*.append(6);
    try (try cache.getPage(3)).*.append(7);
};
