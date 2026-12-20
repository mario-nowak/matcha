// Task 1: the first element of the longer list.
// The small language cannot measure a list, so `?` decides whether the second list is longer.
item firstOfLonger(first: []int, second: []int): *int -> first[_], second[_] = {
    if ? { return *second[0]; }
    return *first[0];
};

var threeNumbers = List(1, 2, 3);
var twoNumbers = List(4, 5);
val firstElement = firstOfLonger(items(threeNumbers), items(twoNumbers));
val value = firstElement.*;
append(threeNumbers, 6);
append(twoNumbers, 7);
