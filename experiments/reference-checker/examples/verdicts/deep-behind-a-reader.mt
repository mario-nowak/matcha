// Accepted: `keep` cannot change the room, because it is behind a read reference.
item Room[place] = moving structure { data: *int -> place; };
item Look[room, roomInner, mine] = moving structure { room: *Room[roomInner] -> room; mine: *int -> mine; };
item keep[room, roomInner, mine](look: &Look[room, roomInner, mine], value: *int -> mine): unit = { look.*.mine = value; };
var x = 1; var y = 2;
var room = Room { data = *y };
var look1 = Look { room = *room, mine = *y };
keep(&look1, *x);
val d = look1.room.*.data;
x = 5;
val v = d.*;
