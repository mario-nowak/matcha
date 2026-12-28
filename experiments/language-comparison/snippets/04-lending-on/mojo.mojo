def main():
    var x = 1
    ref first = x
    ref second = first
    first = 2
    second = 3
    print(x)
