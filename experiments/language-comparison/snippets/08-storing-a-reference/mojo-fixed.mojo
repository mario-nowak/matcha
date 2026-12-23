struct View[origin: ImmOrigin]:
    var target: Pointer[Int, Self.origin]

    def __init__(out self, target: Pointer[Int, Self.origin]):
        self.target = target

def show[origin: ImmOrigin](mut view: View[origin], value: Pointer[Int, origin]):
    view.target = value

def main():
    var a = 1
    var b = 2
    var view = View[ImmOrigin(origin_of(a, b))](Pointer(to=a).as_imm())
    show(view, Pointer(to=b).as_imm())
    print(view.target[])
