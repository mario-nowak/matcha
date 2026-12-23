item View = structure { target: *int; };

item show(view: &View, value: *int): unit = {
    view.*.target = value;
};
