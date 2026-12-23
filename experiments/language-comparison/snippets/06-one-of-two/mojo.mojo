def pick(ref left: Int, ref right: Int) -> ref[left, right] Int:
    if left < right:
        return left
    return right

def main():
    var a = 1
    var b = 2
    ref chosen = pick(a, b)
    b = 5
    var copy = chosen
    print(copy, b)
