explicit frees;
item Entry = moving structure { key: int; page: List<int>; usedAt: int; };
item Cache = moving structure { entries: List<Entry>; capacity: int; clock: int; hits: int; };
item loadPage(key1: int): List<int> = { return List(key1); };
item evictOldest(cache1: &Cache): unit = {
    val kept1 = replace(&cache1.*.entries, List(Entry { key = 0, page = List(0), usedAt = 0 }));
    for entry1 in drain(kept1) { free(entry1); }
};
item getPage(cache2: &Cache, key2: int, spare: &List<int>): &List<int> -> cache2.*.entries, spare.* = {
    cache2.*.clock = cache2.*.clock + 1;
    for entry2 in mutableItems(cache2.*.entries) {
        if ? { entry2.*.usedAt = cache2.*.clock; cache2.*.hits = cache2.*.hits + 1; return &entry2.*.page; }
    }
    if ? { evictOldest(&cache2.*); }
    append(cache2.*.entries, Entry { key = key2, page = loadPage(key2), usedAt = cache2.*.clock });
    for entry3 in mutableItems(cache2.*.entries) { if ? { return &entry3.*.page; } }
    return spare;
};
var spare1 = List(0);
defer free(spare1);
var cache3 = Cache { entries = List(Entry { key = 0, page = List(0), usedAt = 0 }), capacity = 2, clock = 0, hits = 0 };
defer free(cache3);
val page1 = getPage(&cache3, 1, &spare1);
append(page1.*, 5);
val hits1 = cache3.hits;
append(page1.*, hits1);
