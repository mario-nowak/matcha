from arena import Arena

def main():
    var arena = Arena()
    ref first = arena.create_mutable(1)
    ref second = arena.create_mutable(2)
    first = second
    second = 5
    print(first, second)
