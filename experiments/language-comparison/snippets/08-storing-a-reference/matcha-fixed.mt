item show(view: &View { target -> value.* }, value: *int): unit = {
    view.*.target = value;
};
