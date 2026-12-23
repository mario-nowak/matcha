item View = structure { target: *int; };
item show(view: &View { target -> value.* }, value: *int): unit = { view.*.target = value; };
