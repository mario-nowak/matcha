// Rejected: rooms and halls alternate. The caller reaches the result a second time through the hall.
item Room[size, open, width, way] = moving structure { size: *int -> size; door: Door[size, open, width, way]; };
item Door[size, open, width, way] = moving union { Wall: int, Open: &Hall[size, open, width, way] -> open };
item Hall[size, open, width, way] = moving structure { width: *int -> width; back: Exit[size, open, width, way]; };
item Exit[size, open, width, way] = moving union { Dead: int, Way: &Room[size, open, width, way] -> way };
item nextRoom[size](from: &Room[size, size, size, size]): &Room -> size = {
    match &from.*.door {
        Wall(wall) => { }
        Open(hall) => {
            match &hall.*.*.back {
                Dead(dead) => { }
                Way(room) => { return &room.*.*; }
            }
        }
    }
    return nextRoom(&from.*);
};
var a = 1;
var d = 4;
var e = 5;
var room2 = Room { size = *a, door = Door.Wall(0) };
var hall1 = Hall { width = *a, back = Exit.Way(&room2) };
var room1 = Room { size = *a, door = Door.Open(&hall1) };
val got = nextRoom(&room1);
match &hall1.back {
    Dead(dead2) => { }
    Way(again) => {
        again.*.*.size = *d;
        got.*.size = *e;
    }
}
