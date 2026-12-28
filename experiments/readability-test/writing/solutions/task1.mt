item firstOfLonger(first: []int, second: []int): *int -> first[_], second[_] = {
    if ? {
        return *first[0];
    }
    return *second[0];
};
var left = List(1, 2, 3);
var right = List(4, 5);
val chosen = firstOfLonger(items(left), items(right));
val answer = chosen.*;
append(left, 6);
append(right, 7);
