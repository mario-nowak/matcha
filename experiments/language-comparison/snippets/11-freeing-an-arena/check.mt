explicit frees;
val arena1 = Arena { used = 0 };
val node = create(*arena1, 5);
free(arena1);
val copy = node.*;
item Arena = moving structure { used: int; };
trusted item create<T>(arena: *Arena, value: T): *T -> new arena.*;
