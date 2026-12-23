// Accepted: the holder moves, but `r` points to `a`.
item View[place] = structure { target: *int -> place; };
item Holder[place] = moving structure { view: View[place]; own: Box<int>; };
val a = 1;
val holder = Holder { view = View { target = *a }, own = Box(2) };
val r = *holder.view.target.*;
val moved = holder;
val v = r.*;
