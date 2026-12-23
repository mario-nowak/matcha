struct View[origin: ImmOrigin]:
    var target: Pointer[Int, Self.origin]

    def __init__(out self, target: Pointer[Int, Self.origin]):
        self.target = target

def main():
    var a = 1
    var b = 2
    var view = View[ImmOrigin(origin_of(a, b))](Pointer(to=a).as_imm())
    var before = view.target[]
    view.target = Pointer(to=b).as_imm()
    a = 5
    var after = view.target[]
    print(before, after, a)
