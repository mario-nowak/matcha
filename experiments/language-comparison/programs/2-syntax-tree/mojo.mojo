from arena import Arena

struct Expression[nodes: ImmOrigin, source: ImmOrigin](ImplicitlyCopyable):
    var form: Form[Self.nodes, Self.source]
    var line: Int

    def __init__(out self, form: Form[Self.nodes, Self.source], line: Int):
        self.form = form
        self.line = line

comptime Node[nodes: ImmOrigin, source: ImmOrigin] = Pointer[Expression[nodes, source], nodes]

union Form[nodes: ImmOrigin, source: ImmOrigin](ImplicitlyCopyable):
    case number(Int)
    case name(StringSpan[Self.source])
    case add(Node[Self.nodes, Self.source], Node[Self.nodes, Self.source])
    case call(StringSpan[Self.source], Node[Self.nodes, Self.source])

enum SyntaxError(Copyable, Writable):
    case unexpected

struct Parser[source: ImmOrigin]:
    var input: StringSpan[Self.source]
    var position: Int
    var line: Int

    def __init__(out self, input: StringSpan[Self.source]):
        self.input = input
        self.position = 0
        self.line = 1

    def peek(self) -> Int:
        if self.position < self.input.byte_length():
            return Int(self.input.as_bytes()[self.position])
        return 0

    def skip(mut self):
        self.position += 1

    def take_number(mut self) -> Int:
        var number = 0
        while self.peek() >= ord("0") and self.peek() <= ord("9"):
            number = number * 10 + self.peek() - ord("0")
            self.skip()
        return number

    def take_name(mut self) raises SyntaxError -> StringSpan[Self.source]:
        var start = self.position
        while self.peek() >= ord("a") and self.peek() <= ord("z"):
            self.skip()
        if self.position == start:
            raise .unexpected
        return self.input[byte=start:self.position]

def parse_atom[
    nodes: ImmOrigin, source: ImmOrigin
](mut parser: Parser[source], ref[nodes] arena: Arena) raises SyntaxError -> Node[nodes, source]:
    comptime NodeForm = Form[nodes, source]
    var line = parser.line
    if parser.peek() >= ord("0") and parser.peek() <= ord("9"):
        return arena.create(Expression(NodeForm.number(parser.take_number()), line))
    var name = parser.take_name()
    if parser.peek() != ord("("):
        return arena.create(Expression(NodeForm.name(name), line))
    parser.skip()
    var argument = parse_sum(parser, arena)
    parser.skip()
    return arena.create(Expression(NodeForm.call(name, argument), line))

def parse_sum[
    nodes: ImmOrigin, source: ImmOrigin
](mut parser: Parser[source], ref[nodes] arena: Arena) raises SyntaxError -> Node[nodes, source]:
    comptime NodeForm = Form[nodes, source]
    var sum = parse_atom(parser, arena)
    while parser.peek() == ord("+"):
        parser.skip()
        var right = parse_atom(parser, arena)
        sum = arena.create(Expression(NodeForm.add(sum, right), parser.line))
    return sum

# Adds up two numbers. All other nodes stay as they are, so the result can be an old node or a new one.
def simplify[
    nodes: ImmOrigin, source: ImmOrigin
](expression: Node[nodes, source], ref[nodes] arena: Arena) -> Node[nodes, source]:
    comptime NodeForm = Form[nodes, source]
    match expression[].form:
        case .add(old_left, old_right):
            var left = simplify(old_left, arena)
            var right = simplify(old_right, arena)
            if case .number(a) = left[].form:
                if case .number(b) = right[].form:
                    return arena.create(Expression(NodeForm.number(a + b), expression[].line))
            return arena.create(Expression(NodeForm.add(left, right), expression[].line))
        case _:
            return expression

def count_names(expression: Expression) -> Int:
    match expression.form:
        case .number(_):
            return 0
        case .name(_):
            return 1
        case .add(left, right):
            return count_names(left[]) + count_names(right[])
        case .call(_, argument):
            return count_names(argument[])

def main() raises:
    var source: String = "a+f(1+2+b)+3"
    var arena = Arena()
    var parser = Parser(StringSpan(source))
    var tree = parse_sum(parser, arena)
    var simple = simplify(tree, arena)
    print(count_names(tree[]), count_names(simple[]), simple[].line)
