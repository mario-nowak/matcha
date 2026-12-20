// DRAFT from 2026-12-20. This file does not compile. It is the automatic-frees version of
// `lru-cache.explicit-frees.draft.mt`. It uses option B of open point 20.1: the compiler frees memory,
// and resources stay explicit. The header of `todo-server.automatic-frees.draft.mt` lists the rules of option B.
// Put the two files side by side to compare them. Only the frees differ.
// The cache lives longer than one request and changes all the time.
//
// What changes in this program:
// - `Cache.destroy` goes away. It only frees memory, so the compiler generates it.
// - `defer Cache.destroy(^cache)` in `serve` goes away.
// - Each `free(^replace(...))` becomes a plain assignment. The assignment frees the old value first.
// - `free(^self.*.positions.remove(...))` becomes a plain call. The compiler frees the removed key.
// - The three `errdefer free(...)` lines in `put` go away.
// - What stays: `defer connection.close()`, each `try`, the reserves, and `appendWithinCapacity`.
// - The order "each step that can fail comes first" no longer protects memory. It still keeps the cache consistent.
//
// A key-value cache for a server, with a fixed capacity:
//     GET key          sends the value, or 404
//     PUT key value    stores the value
// When the cache is full, a new key evicts the entry that was used longest ago.
// The order of use is a doubly linked list: each entry knows the next newer and the next older entry.
//
// Findings:
// 1. The natural version, with entries that point at each other, cannot be written. See the first attempt below.
//    The working version keeps the entries in one list and links them by index. Safe Rust does the same.
//    Rust's own linked list and the popular `lru` crate use `unsafe` instead.
// 2. An index is not checked like a reference. A stale index is a logic bug: it reads the wrong entry.
//    It is still memory safe, because each access checks the bounds.
// 3. The map cannot point at the keys inside the entries, because both are fields of the same `Cache`.
//    That would be a structure that points into itself. So each key is stored twice.
// 4. No line in this program names a free. The explicit version needs `destroy`, a `free(^replace(...))` for each
//    value that is overwritten, and three `errdefer` lines in `put`.
// 5. Two things work better than in Rust:
//    - `pushNewest` writes one entry and `self.newest` at the same time. They are different paths.
//    - `get` takes `&Cache` but returns a read reference. While the value is in use, the cache can still be
//      read. In Rust, the result of `fn get(&mut self) -> &V` keeps the whole cache borrowed for writing.

// # First attempt: entries that point at each other
//
//     item Node = moving structure {
//         key: String;
//         value: String;
//         newer: &Node;
//         older: &Node;
//     };
//
// It fails three times:
// 1. Ownership. Each node is reached from two neighbours, but references own nothing. So the nodes must live
//    somewhere else, for example in a `List<Node>`. Then each link points into that list, and the list cannot
//    grow while any link exists.
// 2. `&` links. Each node has two neighbours that point at it with `&`. That is two writers for one place.
// 3. `*` links. Moving an entry to the front writes three entries. Each of them is read by a `*` link from a
//    neighbour, so each write is an error.

item { Allocator, OutOfMemory } = import "standard/memory";
item { Io, Connection, Listener, IoError } = import "standard/io";
item { Map } = import "standard/map";

val NO_ENTRY = -1;

item Entry = moving structure {
    key: String;
    value: String;
    newer: int;
    older: int;
};

item Cache = moving structure {
    entries: List<Entry>;
    positions: Map<String, int>;   // Owns a second copy of each key. See finding 3.
    newest: int;
    oldest: int;
    capacity: int;
    allocator: Allocator;

    item create(capacity: int, allocator: Allocator): Cache = .{
        entries = List<Entry>.empty(allocator),
        positions = Map<String, int>.empty(allocator),
        newest = NO_ENTRY,
        oldest = NO_ENTRY,
        capacity = capacity,
        allocator = allocator,
    };

    // Returns the value and marks the entry as the newest.
    item get(self: &Cache, key: text): ?text -> self.*.entries[_].value.* = {
        val index = match self.*.positions.get(key) {
            .Some(index) => index,
            .None => return .None,
        };
        self.*.unlink(index);
        self.*.pushNewest(index);
        return .Some(self.*.entries.items()[index].value.asText());
    };

    item put(self: &Cache, key: text, value: text): unit ! OutOfMemory = {
        var new_value = try String(value, self.*.allocator);
        match self.*.positions.get(key) {
            .Some(index) => {
                // The assignment frees the old value first.
                self.*.entries.at(index).*.value = new_value;
                self.*.unlink(index);
                self.*.pushNewest(index);
                return;
            },
            .None => {},
        }

        // Each step that can fail comes first, so a failure leaves the cache unchanged.
        var entry_key = try String(key, self.*.allocator);
        var map_key = try String(key, self.*.allocator);
        try self.*.positions.reserve(1);
        try self.*.entries.reserve(1);

        // Nothing below can fail.
        val index = if self.*.entries.length < self.*.capacity {
            self.*.entries.appendWithinCapacity(^Entry {
                key = entry_key,
                value = new_value,
                newer = NO_ENTRY,
                older = NO_ENTRY,
            });
            self.*.entries.length - 1
        } else {
            self.*.evictOldest(^entry_key, ^new_value)
        };
        self.*.positions.putWithinCapacity(^map_key, index);
        self.*.pushNewest(index);
    };

    // Reuses the slot of the oldest entry for a new key and value, and frees the old ones.
    item evictOldest(self: &Cache, ^key: String, ^value: String): int = {
        val index = self.*.oldest;
        self.*.unlink(index);
        val entry = self.*.entries.at(index);                      // entry -> self.*.entries[_]
        self.*.positions.remove(entry.*.key.asText());             // Another field: `entry` stays valid.
        entry.*.key = key;
        entry.*.value = value;
        return index;
    };

    item unlink(self: &Cache, index: int): unit = {
        val newer = self.*.entries.items()[index].newer;
        val older = self.*.entries.items()[index].older;
        if newer == NO_ENTRY {
            self.*.newest = older;
        } else {
            self.*.entries.at(newer).*.older = older;
        }
        if older == NO_ENTRY {
            self.*.oldest = newer;
        } else {
            self.*.entries.at(older).*.newer = newer;
        }
    };

    item pushNewest(self: &Cache, index: int): unit = {
        val entry = self.*.entries.at(index);   // entry -> self.*.entries[_]
        entry.*.older = self.*.newest;          // Reads another field while `entry` writes: allowed.
        entry.*.newer = NO_ENTRY;
        if self.*.newest == NO_ENTRY {
            self.*.oldest = index;
        } else {
            self.*.entries.at(self.*.newest).*.newer = index; // `entry` is no longer used, so this is allowed.
        }
        self.*.newest = index;
    };
};

// # The server

// The texts point into the read buffer.
item Request = union {
    Get: text,
    Put: KeyValue,
};

item KeyValue = structure {
    key: text;
    value: text;
};

item RequestError = error {
    BadRequest,
};

item parseRequest(bytes: []byte): Request -> bytes[_] ! RequestError = {
    val line = validateText(bytes) catch {
        else => return .BadRequest
    };
    if line.startsWith("GET ") {
        return .Get(line[4..]);
    }
    if line.startsWith("PUT ") {
        val parts = line[4..].splitOnce(' ') catch {
            else => return .BadRequest
        };
        return .Put(KeyValue { key = parts.before, value = parts.after });
    }
    return .BadRequest;
};

item handle(connection: &Connection, cache: &Cache): unit ! RequestError || IoError || OutOfMemory = {
    var buffer: [4096]byte;
    val count = try connection.*.readInto(buffer[..]);
    match try parseRequest(buffer[0..count]) {
        .Get(key) => {
            val value = match cache.*.get(key) {
                .Some(value) => value,                        // value -> cache
                .None => return try connection.*.writeAll("404 Not Found"),
            };
            try connection.*.writeAll(value);                 // The last use. The cache is free again.
        },
        .Put(pair) => {
            try cache.*.put(pair.key, pair.value);
        },
    }
};

// The cache lives as long as the server. Each request borrows it with `&`, so requests run one at a time.
item serve(listener: &Listener, allocator: Allocator): unit = {
    var cache = Cache.create(1000, allocator);
    while true {
        var connection = listener.*.accept() catch {
            else => continue
        };
        defer connection.close();
        handle(&connection, &cache) catch {
            else => connection.writeAll("500 Internal Server Error") catch {
                else => {}
            }
        };
    }
};
