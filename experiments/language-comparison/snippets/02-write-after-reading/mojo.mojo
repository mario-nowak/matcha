def main():
    var total = 1
    ref reader = total
    var copy = reader
    total = 5
    print(copy, total)
