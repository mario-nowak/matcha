item callTwice(action: &(int) => unit): unit = {
    action(1);
    action(2);
};

item addTwice(total: &int): unit = {
    var adder = [^total] (amount: int) => { total.* = total.* + amount; };
    callTwice(&adder);
};

item latest(source: *() => *int): *int -> source.* = {
    source();
    return source();
};

var counter = 10;
addTwice(&counter);
val pointAtCounter = () => *counter;
val got = latest(*pointAtCounter);
val readValue = got.*;
counter = 0;
