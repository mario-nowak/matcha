struct Node[names: ImmOrigin](Movable):
    var name: Pointer[Int, Self.names]
    var next: List[Self]

    def __init__(out self, name: Pointer[Int, Self.names]):
        self.name = name
        self.next = []

def set_name[names: ImmOrigin](mut node: Node[names], text: Pointer[Int, names]):
    node.name = text

def next_name[names: ImmOrigin](node: Node[names], fallback: Pointer[Int, names]) -> Pointer[Int, names]:
    if not node.next:
        return fallback
    return node.next[0].name

def main():
    var old = 1
    var fresh = 2
    comptime Names = ImmOrigin(origin_of(old, fresh))
    var second = Node[Names](Pointer(to=old).as_imm())
    var first = Node[Names](Pointer(to=old).as_imm())
    first.next.append(second^)
    set_name(first, Pointer(to=fresh).as_imm())
    var name = next_name(first, Pointer(to=old).as_imm())
    fresh = 3
    var copy = name[]
    print(copy, fresh)
