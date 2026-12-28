from std.memory import OwnedPointer

@fieldwise_init
struct Type:
    var name: String
    var size: Int

struct Symbol[source: ImmOrigin, types: ImmOrigin](ImplicitlyCopyable):
    var name: StringSpan[Self.source]
    var type: Pointer[Type, Self.types]

    def __init__(out self, name: StringSpan[Self.source], type: Pointer[Type, Self.types]):
        self.name = name
        self.type = type

enum TypeError(Copyable, Writable):
    case unknown_name
    case mismatch

struct Scope[source: ImmOrigin, types: ImmOrigin]:
    var symbols: List[Symbol[Self.source, Self.types]]
    var depth: Int

    def __init__(out self):
        self.symbols = []
        self.depth = 0

    def declare(mut self, name: StringSpan[Self.source], type: Pointer[Type, Self.types]):
        self.symbols.append(Symbol(name, type))

    def look_up(self, name: StringSpan[Self.source]) raises TypeError -> Pointer[Type, Self.types]:
        for symbol in reversed(self.symbols):
            if symbol.name == name:
                return symbol.type
        raise .unknown_name

struct Node[source: ImmOrigin, types: ImmOrigin](Movable):
    var type: Optional[Pointer[Type, Self.types]]
    var form: Form[Self.source, Self.types]

    def __init__(out self, var form: Form[Self.source, Self.types]):
        self.type = None
        self.form = form^

union Form[source: ImmOrigin, types: ImmOrigin](Movable):
    case name(StringSpan[Self.source])
    case add(OwnedPointer[Node[Self.source, Self.types]], OwnedPointer[Node[Self.source, Self.types]])
    case bind(StringSpan[Self.source], OwnedPointer[Node[Self.source, Self.types]], OwnedPointer[Node[Self.source, Self.types]])

def check[
    source: ImmOrigin, types: ImmOrigin
](mut node: Node[source, types], mut scope: Scope[source, types]) raises TypeError -> Pointer[Type, types]:
    var type: Pointer[Type, types]
    match node.form:
        case .name(name):
            type = scope.look_up(name)
        case .add(ref left, ref right):
            type = check(left[], scope)
            var other = check(right[], scope)
            if type[].name != other[].name:
                raise .mismatch
        case .bind(name, ref value, ref body):
            var value_type = check(value[], scope)
            scope.declare(name, value_type)
            scope.depth += 1
            type = check(body[], scope)
            _ = scope.symbols.pop()
    node.type = type
    return type

def main() raises:
    var int_type = Type("int", 8)
    var text: String = "a b"
    comptime S = type_of(StringSpan(text)[byte=0:1].as_imm()).origin
    comptime T = ImmOrigin(origin_of(int_type))
    var a = StringSpan(text)[byte=0:1].as_imm()
    var b = StringSpan(text)[byte=2:3].as_imm()
    var scope = Scope[S, T]()
    scope.declare(a, Pointer(to=int_type).as_imm())
    var body = Node[S, T](Form[S, T].add(OwnedPointer(Node[S, T](Form[S, T].name(a))), OwnedPointer(Node[S, T](Form[S, T].name(b)))))
    var tree = Node[S, T](Form[S, T].bind(b, OwnedPointer(Node[S, T](Form[S, T].name(a))), OwnedPointer(body^)))
    var type = check(tree, scope)
    print(type[].name, scope.depth, tree.type.value()[].size)
