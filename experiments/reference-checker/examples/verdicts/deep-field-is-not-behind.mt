// Strict: the signature gives `value` and the `data` behind the room no common place.
item Room[place] = moving structure { data: *int -> place; };
item House[rooms, data] = moving structure { room: &Room[data] -> rooms; };
item set(house: &House, value: *int): unit = { house.*.room.*.data = value; };
