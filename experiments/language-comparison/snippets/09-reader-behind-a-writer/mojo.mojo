struct Parser[origin: ImmOrigin]:
    var tokens: Span[Int, Self.origin]
    var position: Int

    def __init__(out self, tokens: Span[Int, Self.origin]):
        self.tokens = tokens
        self.position = 0

    def next(mut self) -> ref[Self.origin] Int:
        self.position += 1
        return self.tokens[self.position]

def main():
    var source: List[Int] = [1, 2, 3]
    var parser = Parser(Span(source).as_imm())
    ref first = parser.next()
    ref second = parser.next()
    var sum = first + second
    print(sum)
