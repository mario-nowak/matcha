struct Node[names: ImmOrigin, comments: ImmOrigin](Movable):
    var name: Pointer[Int, Self.names]
    var comment: Pointer[Int, Self.comments]
    var next: List[Self]

    def __init__(out self, name: Pointer[Int, Self.names], comment: Pointer[Int, Self.comments]):
        self.name = name
        self.comment = comment
        self.next = []

def rename[names: ImmOrigin](mut node: Node[names, _], text: Pointer[Int, names]):
    node.name = text
    if node.next:
        rename(node.next[0], text)

def main():
    var old = 1
    var fresh = 2
    comptime Names = ImmOrigin(origin_of(old, fresh))
    var second = Node[Names](Pointer(to=old).as_imm(), Pointer(to=old).as_imm())
    var first = Node[Names](Pointer(to=old).as_imm(), Pointer(to=old).as_imm())
    first.next.append(second^)
    rename(first, Pointer(to=fresh).as_imm())
    var comment = first.comment
    fresh = 3
    var copy = comment[]
    print(copy, fresh)
