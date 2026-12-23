// Strict: the arrow covers the reference `room`, but not the `data` behind it. An arrow without a field does.
item Room = moving structure { data: *int; };
item House = moving structure { room: &Room; };
item set(house: &House { room -> value.* }, value: *int): unit = { house.*.room.*.data = value; };
