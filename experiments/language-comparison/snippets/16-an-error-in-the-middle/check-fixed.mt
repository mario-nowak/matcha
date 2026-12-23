explicit frees;
item load(): int ! = { if ? { fail; } return 1; };
item make(): Box<int> ! = {
    val box = Box(1);
    errdefer free(box);
    val number = try load();
    return box;
};
val made = try make();
free(made);
