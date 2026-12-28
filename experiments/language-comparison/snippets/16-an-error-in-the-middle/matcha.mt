item load(): int ! LoadError = { ... };

item make(allocator: Allocator): Box<int> ! LoadError | OutOfMemory = {
    var box = try Box(1, allocator);
    box.getMutable().* = try load();
    return box;
};
