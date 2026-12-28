def main():
    var numbers: List[Int] = [1, 2]
    ref first = numbers[0]
    numbers.append(3)
    var copy = first
    print(copy)
