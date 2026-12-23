# Mojo has no arena in its standard library. This is a small one for the examples. It never frees single values.
from std.memory import Layout, alloc

struct Arena(Movable):
    var used: Int

    def __init__(out self):
        self.used = 0

    # The caller only sees that the result belongs to the arena. Read access is enough, because old values do not change.
    def create[T: Movable, origin: ImmOrigin](ref[origin] self, var value: T) -> Pointer[T, origin]:
        var place = alloc(Layout[T](length=1)).unsafe_leak()
        place.unsafe_write(value^)
        return place.as_imm().unsafe_origin_cast[origin]()

    def create_mutable[T: Movable](mut self, var value: T) -> ref[self] T:
        var place = alloc(Layout[T](length=1)).unsafe_leak()
        place.unsafe_write(value^)
        return place.unsafe_origin_cast[origin_of(self)]()[]
