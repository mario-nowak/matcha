var x = 1;
var y = 2;
var writers = List(&x, &y);
for w in drain(writers) {
    w.* = 5;
}
