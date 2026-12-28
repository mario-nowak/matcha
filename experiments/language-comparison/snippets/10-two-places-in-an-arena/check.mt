var arena1 = Arena { used = 0 };
val first = createMutable(*arena1, 1);
val second = createMutable(*arena1, 2);
first.* = second.*;
second.* = 5;
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
trusted item createMutable<T>(arena: *Arena, value: T): &T -> new arena.*;
