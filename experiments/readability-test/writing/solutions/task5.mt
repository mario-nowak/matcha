explicit frees;
item Pair = moving structure { first: Box<int>; second: Box<int>; };
item check(): unit ! = {
    if ? {
        fail;
    }
};
item makePair(): Pair ! = {
    val first = Box(1);
    errdefer free(first);
    try check();
    val second = Box(2);
    errdefer free(second);
    try check();
    return Pair { first = first, second = second };
};
val pair = try makePair();
val sum = pair.first.* + pair.second.*;
free(pair);
