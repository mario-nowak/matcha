var count = 1;
val peek = () => {
    return &count;
};
val a = peek();
val b = peek();
a.* = 2;
b.* = 3;
