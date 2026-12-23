var arena = Arena { used = 0 };
var other = Arena { used = 0 };
var ar = &arena;
val c = &ar.*;
ar = &other;
val d = c;

// The arena. It is ordinary code, and the checker only sees the `new` arrow.
item Arena = moving structure { used: int; };
