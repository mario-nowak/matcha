from std.memory import OwnedPointer

def load() raises -> Int:
    return 7

def make() raises -> OwnedPointer[Int]:
    var box = OwnedPointer(1)
    box[] = load()
    return box^

def main() raises:
    print(make()[])
