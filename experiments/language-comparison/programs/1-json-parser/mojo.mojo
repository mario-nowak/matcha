union Json[origin: ImmOrigin](Movable):
    case number(Int)
    case text(StringSpan[Self.origin])
    case list(List[Self])
    case object(List[Member[Self.origin]])

struct Member[origin: ImmOrigin](Movable):
    var key: StringSpan[Self.origin]
    var value: Json[Self.origin]

    def __init__(out self, key: StringSpan[Self.origin], var value: Json[Self.origin]):
        self.key = key
        self.value = value^

enum JsonError(Copyable, Writable):
    case unexpected

struct Parser[origin: ImmOrigin]:
    var input: StringSpan[Self.origin]
    var position: Int

    def __init__(out self, input: StringSpan[Self.origin]):
        self.input = input
        self.position = 0

    def peek(self) -> Int:
        if self.position < self.input.byte_length():
            return Int(self.input.as_bytes()[self.position])
        return 0

    def skip(mut self):
        self.position += 1

    def skip_whitespace(mut self):
        while self.peek() == ord(" "):
            self.skip()

    def expect(mut self, character: Int) raises JsonError:
        if self.peek() != character:
            raise .unexpected
        self.skip()

    def parse_text(mut self) raises JsonError -> StringSpan[Self.origin]:
        self.expect(ord('"'))
        var start = self.position
        while self.peek() != ord('"'):
            if self.peek() == 0:
                raise .unexpected
            self.skip()
        var end = self.position
        self.skip()
        return self.input[byte=start:end]

    def parse_number(mut self) raises JsonError -> Json[Self.origin]:
        var start = self.position
        var number = 0
        while self.peek() >= ord("0") and self.peek() <= ord("9"):
            number = number * 10 + self.peek() - ord("0")
            self.skip()
        if self.position == start:
            raise .unexpected
        return .number(number)

    def parse_list(mut self) raises JsonError -> Json[Self.origin]:
        self.expect(ord("["))
        var values: List[Json[Self.origin]] = []
        while self.peek() != ord("]"):
            values.append(self.parse_value())
            self.skip_whitespace()
            if self.peek() == ord(","):
                self.skip()
        self.skip()
        return .list(values^)

    def parse_object(mut self) raises JsonError -> Json[Self.origin]:
        self.expect(ord("{"))
        var members: List[Member[Self.origin]] = []
        self.skip_whitespace()
        while self.peek() != ord("}"):
            var key = self.parse_text()
            self.skip_whitespace()
            self.expect(ord(":"))
            members.append(Member(key, self.parse_value()))
            self.skip_whitespace()
            if self.peek() == ord(","):
                self.skip()
                self.skip_whitespace()
        self.skip()
        return .object(members^)

    def parse_value(mut self) raises JsonError -> Json[Self.origin]:
        self.skip_whitespace()
        if self.peek() == ord("{"):
            return self.parse_object()
        if self.peek() == ord("["):
            return self.parse_list()
        if self.peek() == ord('"'):
            return .text(self.parse_text())
        return self.parse_number()

# The text lives as long as the input, not as long as the tree.
def find_text[
    origin: ImmOrigin
](json: Json[origin], name: StringSpan) -> Optional[StringSpan[origin]]:
    match json:
        case .object(members):
            for i in range(len(members)):
                if members[i].key == name:
                    match members[i].value:
                        case .text(content):
                            return content
                        case _:
                            return None
            return None
        case _:
            return None

def read_title[
    origin: ImmOrigin
](input: StringSpan[origin]) raises JsonError -> Optional[StringSpan[origin]]:
    var parser = Parser(input)
    var json = parser.parse_value()
    return find_text(json, "title")

def main() raises:
    var input: String = '{"id": 7, "tags": ["a", "b"], "title": "Milk"}'
    print(read_title(StringSpan(input)).value())
