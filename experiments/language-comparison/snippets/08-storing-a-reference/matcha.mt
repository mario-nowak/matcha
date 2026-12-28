item View[place] = structure { target: *int -> place; };

item show(view: &View, value: *int): unit = {
    view.*.target = value;
};
