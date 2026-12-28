// Strict: the result points to the left view, so its brackets must say `lefts`. The caller would see it anyway.
item View[place] = structure { target: *int -> place; };
item Two[lefts, rights] = structure { left: View[lefts]; right: View[rights]; };
item first[lefts, rights](two: *Two[lefts, rights]): *View[rights] -> two.*.left = { return *two.*.left; };
