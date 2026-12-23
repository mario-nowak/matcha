var count = 1;
var bump = () => {
    return &count;
};
val a = bump();
val b = bump();
a.* = 2;
b.* = 3;
