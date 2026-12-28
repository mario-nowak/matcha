item Counter = moving union { Own: int, Shared: &int };
item bump(counter: &Counter): unit = {
    match &counter.* {
        Own(count) => {
            count.* = count.* + 1;
        }
        Shared(target) => {
            val inner = &target.*.*;
            inner.* = inner.* + 1;
        }
    }
};
var hits = 5;
var shared = Counter.Shared(&hits);
bump(&shared);
bump(&shared);
val sharedResult = hits;
var own = Counter.Own(1);
bump(&own);
var ownResult = 0;
match own {
    Own(ownCount) => {
        ownResult = ownCount.*;
    }
    Shared(unused) => {
    }
}
