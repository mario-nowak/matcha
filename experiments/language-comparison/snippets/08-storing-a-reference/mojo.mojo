struct View[origin: ImmOrigin]:
    var target: Pointer[Int, Self.origin]

    def __init__(out self, target: Pointer[Int, Self.origin]):
        self.target = target

def show(mut view: View, ref value: Int):
    view.target = Pointer(to=value)

def main():
    var a = 1
    var b = 2
    var view = View(Pointer(to=a))
    show(view, b)
    print(view.target[])
