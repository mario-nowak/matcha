item make(allocator: Allocator): Box<int> ! LoadError | OutOfMemory = {
    var box = try Box(1, allocator);
    errdefer free(^box);
    box.getMutable().* = try load();
    return box;
};
