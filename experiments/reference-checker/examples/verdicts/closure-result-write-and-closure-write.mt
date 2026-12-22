// Rejected: two results of the same closure write the same place.
var x = 1;
var give = () => { return &x; };
val one = give();
val two = give();
one.* = 5;
two.* = 6;
