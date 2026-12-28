struct Tree(Movable):
    var leaf: Int
    var branch: List[Fork]

    def __init__(out self, leaf: Int):
        self.leaf = leaf
        self.branch = []

@fieldwise_init
struct Fork(Movable):
    var left: Tree
    var right: Tree

def right_of(fork: Fork) -> ref[fork.right] Tree:
    return fork.right

def count_leaves(tree: Tree) -> Int:
    if not tree.branch:
        return 1
    return count_leaves(tree.branch[0].left) + count_leaves(tree.branch[0].right)

def main():
    var pair = Fork(Tree(1), Tree(2))
    ref right = right_of(pair)
    pair.left = Tree(0)
    var count = count_leaves(right)
    print(count)
