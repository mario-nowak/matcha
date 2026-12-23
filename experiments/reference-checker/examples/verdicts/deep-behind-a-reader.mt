// Accepted: `keep` cannot change the room, because it is behind a read reference.
item Room = moving structure { data: *int; };
item Look = moving structure { room: *Room; mine: *int; };
item keep(look: &Look -> value.*, value: *int): unit = { look.*.mine = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var look1 = Look { room = *room, mine = *y };
keep(&look1, *x);
val d = look1.room.*.data;
x = 5;
val v = d.*;
