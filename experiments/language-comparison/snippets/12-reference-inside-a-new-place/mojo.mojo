from arena import Arena

@fieldwise_init
struct Link[origin: ImmOrigin]:
    var target: Pointer[Int, Self.origin]

def remember[
    region: ImmOrigin, origin: ImmOrigin
](ref[region] arena: Arena, value: Pointer[Int, origin]) -> Pointer[Link[origin], region]:
    return arena.create(Link(value))

def main():
    var a = 1
    var arena = Arena()
    var link = remember(arena, Pointer(to=a).as_imm())
    a = 5
    var copy = link[].target[]
    print(copy, a)
