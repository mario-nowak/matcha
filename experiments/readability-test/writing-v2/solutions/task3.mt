item callTwice(action: &(int) => unit): unit = {
    action(1);
    action(2);
};
item addTwice(counter: &int): unit = {
    var bump = [^counter] (amount: int) => { counter.* = counter.* + amount; };
    callTwice(&bump);
};
item latest(getter: *() => *int): *int -> getter.* = {
    val ignored = getter();
    return getter();
};
var count = 10;
addTwice(&count);
val reader = () => *count;
val seen = latest(*reader);
val value = seen.*;
count = 0;
