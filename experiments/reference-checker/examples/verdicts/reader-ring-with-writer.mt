// Rejected: a ring can lead on through a write reference, and `spin` writes the next ring.
item Ring[read, write] = moving structure { value: int; link: Link[read, write]; };
item Link[read, write] = moving union { Stop: int, Read: *Ring[read, write] -> read, Write: &Ring[read, write] -> write };
item spin(ring: &Ring): unit = {
    ring.*.value = 9;
    match &ring.*.link { Stop(stop) => { } Read(read) => { } Write(write) => { spin(&write.*.*); } }
};
var first = Ring { value = 1, link = Link.Stop(0) };
var second = Ring { value = 2, link = Link.Write(&first) };
val zero = 0;
var seen = *zero;
match second.link { Stop(stop2) => { } Read(read2) => { } Write(write2) => { seen = *write2.*.*.value; } }
spin(&second);
val v = seen.*;
