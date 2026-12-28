item show[place](view: &View[place], value: *int -> place): unit = {
    view.*.target = value;
};
