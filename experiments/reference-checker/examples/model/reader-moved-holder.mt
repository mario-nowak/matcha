// Accepted: the holder moves, but `r` points to `a`.
item View = structure { target: *int; };
item Holder = moving structure { view: View; own: Box<int>; };
val a = 1;
val holder = Holder { view = View { target = *a }, own = Box(2) };
val r = *holder.view.target.*;
val moved = holder;
val v = r.*;
