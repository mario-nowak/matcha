import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

const structures = [
    "item Node = structure { value: int; next: Link; };",
    "item Link = union { End: int, Next: *Node };",
    "item Tree = moving union { Leaf: int, Branch: Box<Fork> };",
    "item Fork = moving structure { left: Tree; right: Tree; };",
];

// Line numbers in the tests count from the first line after the structures, and after the mode line.
function checkAutomatic(lines: string[]): Verdict {
    const result = checkProgram(parseProgram([...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length };
}

function checkExplicit(lines: string[]): Verdict {
    const result = checkProgram(parseProgram(["explicit frees;", ...structures, ...lines].join("\n")));

    return result.accepted ? result : { ...result, line: result.line - structures.length - 1 };
}

// Line numbers count from the first declaration.
function checkDeclarations(declarations: string[]): Verdict {
    return checkProgram(parseProgram(declarations.join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

// Lines 1 to 13. R55: `node.*.*` is every node that `node.*` leads to.
const last = [
    "item last(node: *Node): *Node -> node.*, node.*.* = {",
    "    var current = node;",
    "    while ? {",
    "        match current.*.next {",
    "            End(code) => {",
    "            }",
    "            Next(following) => {",
    "                current = following.*;",
    "            }",
    "        }",
    "    }",
    "    return current;",
    "};",
];

// Lines 14 to 18: a chain of any length in an arena.
const chain = [
    "var pool = Arena();",
    "var head = create(pool, Node { value = 0, next = Link.End(0) });",
    "while ? {",
    "    head = create(pool, Node { value = 1, next = Link.Next(head) });",
    "}",
];

// Lines 14 to 16: a chain of two nodes. The first node can be written through `first`.
const writableChain = ["var pool = Arena();", "val first = createMutable(pool, Node { value = 0, next = Link.End(0) });", "val head = create(pool, Node { value = 1, next = Link.Next(*first.*) });"];

// Lines 1 to 11.
const leftmost = [
    "item leftmost(root: *Tree): *Tree -> root.* = {",
    "    var found = root;",
    "    match root.* {",
    "        Leaf(leafValue) => {",
    "        }",
    "        Branch(rootFork) => {",
    "            found = leftmost(*rootFork.*.*.left);",
    "        }",
    "    }",
    "    return found;",
    "};",
];

// Line 12: a tree with two levels of forks.
const deepTree = ["var tree = Tree.Branch(Box(Fork { left = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) })), right = Tree.Leaf(3) }));"];

// Lines 1 to 6: an owned tree whose leaves hold references, and three points for them.
const refTreeDeclarations = [
    "item Point = structure { x: int; y: int; };",
    "item RefTree = moving union { Spot: *Point, Branch: Box<RefFork> };",
    "item RefFork = moving structure { left: RefTree; right: RefTree; };",
    "var a = Point { x = 1, y = 2 };",
    "var b = Point { x = 3, y = 4 };",
    "var c = Point { x = 5, y = 6 };",
];

// Line 7: the left leaf of the first fork points at `b`. The left leaf of the second fork points at `a`.
const refTreeWithDeepA = "var tree = RefTree.Branch(Box(RefFork { left = RefTree.Spot(*b), right = RefTree.Branch(Box(RefFork { left = RefTree.Spot(*a), right = RefTree.Spot(*b) })) }));";

// Reads the left leaf of the second fork through `fork`, a reference to the box of the first fork.
const readDeepLeftLeaf = [
    "match fork.*.*.right {",
    "    Spot(middle) => {",
    "    }",
    "    Branch(inner) => {",
    "        match inner.*.*.left {",
    "            Spot(deep) => {",
    "                val seen = deep.*.*.x;",
    "            }",
    "            Branch(deeper) => {",
    "            }",
    "        }",
    "    }",
    "}",
];

const indent = (lines: string[]): string[] => lines.map((line) => `        ${line}`);

describe("recursive structures", () => {
    it("accepts the chain when checking a walk to its last node with while and match", () => {
        const result = checkAutomatic([...last, ...chain, "val tail = last(head);", "val total = tail.*.value;"]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the example programs when checking a chain and a tree of the slice", () => {
        const chainProgram = ["var pool = Arena();", "val tail = create(pool, Node { value = 2, next = Link.End(0) });", "val head = create(pool, Node { value = 1, next = Link.Next(tail) });", "val total = head.*.value;"];
        const treeProgram = ["var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));", "match tree {", "    Leaf(leafValue) => {", "        val copied = leafValue.*;", "    }", "    Branch(fork) => {", "        val forkRef = fork;", "    }", "}"];

        expect(checkAutomatic(chainProgram)).toEqual({ accepted: true });
        expect(checkAutomatic(treeProgram)).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a write to a node while a reference from last is used", () => {
        const result = checkAutomatic([...last, ...writableChain, "val found = last(head);", "first.*.value = 5;", "val seen = found.*.value;"]);

        expectRejection(result, "L2 stable reader", 18);
    });

    it("rejects with L2 when checking a free of the arena while a node from last is used", () => {
        const result = checkExplicit([...last, ...chain, "val found = last(head);", "free(pool);", "val seen = found.*.value;"]);

        expectRejection(result, "L2 stable reader", 20);
    });

    it("rejects with L6 when checking a walk to the last node and the arrow names only the first node's fields", () => {
        const result = checkAutomatic(["item lastValue(node: *Node): *int -> node.*.value = {", "    var current = node;", "    while ? {", "        match current.*.next {", "            End(code) => {", "            }", "            Next(following) => {", "                current = following.*;", "            }", "        }", "    }", "    return *current.*.value;", "};"]);

        expectRejection(result, "L6 honest signature", 12);
    });

    it("rejects with L6 when checking a walk to the last node and the arrow names only the first node", () => {
        // A plain arrow does not cross references: `node.*` is the first node only. `node.*.*` names the nodes behind it.
        const result = checkAutomatic([...last.slice(0, 1).map((line) => line.replace("-> node.*, node.*.*", "-> node.*")), ...last.slice(1)]);

        expectRejection(result, "L6 honest signature", 12);
    });

    it("rejects with L6 when checking a plain arrow on a structure and the result is a reference stored in a field", () => {
        const result = checkDeclarations(["item Point = structure { x: int; y: int; };", "item Pair = structure { start: *Point; end: *Point; };", "item firstOf(pair: *Pair): *Point -> pair.* = {", "    return pair.*.start;", "};"]);

        expectRejection(result, "L6 honest signature", 4);
    });

    it("rejects with L2 at the write to the target when checking a result through a field arrow after its structure is freed", () => {
        // With `-> pair.*.*` the caller resolves the result to the point itself, not to the pair. So the end of `inner`
        // frees nothing the result needs, and the write to `target` is the error.
        const result = checkDeclarations([
            "item Point = structure { x: int; y: int; };",
            "item Pair = structure { start: *Point; end: *Point; };",
            "item firstOf(pair: *Pair): *Point -> pair.*.* = {",
            "    return pair.*.start;",
            "};",
            "var target = Point { x = 1, y = 2 };",
            "var other = Point { x = 3, y = 4 };",
            "var found = *other;",
            "{",
            "    val inner = Pair { start = *target, end = *target };",
            "    found = firstOf(*inner);",
            "}",
            "target.x = 5;",
            "val seen = found.*.x;",
        ]);

        expectRejection(result, "L2 stable reader", 13);
    });

    it("accepts the tree when checking an owned tree built from boxes that is matched and freed in explicit mode", () => {
        const result = checkExplicit([
            "var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Branch(Box(Fork { left = Tree.Leaf(2), right = Tree.Leaf(3) })) }));",
            "match tree {",
            "    Leaf(leafValue) => {",
            "        val copied = leafValue.*;",
            "    }",
            "    Branch(fork) => {",
            "        val right = *fork.*.*.right;",
            "        match right.* {",
            "            Leaf(innerValue) => {",
            "                val innerCopy = innerValue.*;",
            "            }",
            "            Branch(deeper) => {",
            "                val deepLeft = *deeper.*.*.left;",
            "            }",
            "        }",
            "    }",
            "}",
            "free(tree);",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L7 when checking an owned tree in explicit mode that is never freed", () => {
        const result = checkExplicit(["var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));"]);

        expectRejection(result, "L7 nothing forgotten", 1);
    });

    it("rejects with L2 when checking an assignment to the tree while a reference into a deep subtree is used", () => {
        const result = checkAutomatic([...leftmost, ...deepTree, "val deepest = leftmost(*tree);", "tree = Tree.Leaf(0);", "val seen = deepest;"]);

        expectRejection(result, "L2 stable reader", 14);
    });

    it("accepts the assignment when checking an assignment to the tree after the last use of the reference into a deep subtree", () => {
        const result = checkAutomatic([...leftmost, ...deepTree, "val deepest = leftmost(*tree);", "val seen = deepest;", "tree = Tree.Leaf(0);"]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a replace of the tree while a reference into a subtree is used in explicit mode", () => {
        const result = checkExplicit([
            "var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));",
            "match tree {",
            "    Leaf(leafValue) => {",
            "    }",
            "    Branch(fork) => {",
            "        val subtree = *fork.*.*.right;",
            "        val old = replace(&tree, Tree.Leaf(0));",
            "        free(old);",
            "        val seen = subtree;",
            "    }",
            "}",
            "free(tree);",
        ]);

        expectRejection(result, "L2 stable reader", 7);
    });

    it("rejects with L2 when checking a write into the left subtree of a fork in a summary while a reference into its right subtree is used", () => {
        // Every fork in a box of a tree is the summary `root.*.Branch.box**`, so `left` and `right` of the first fork and
        // of every deeper fork are the same two places. The write goes through the box, so it is a write to the box that
        // holds the whole summary (R25, R13). The call keeps only a `keep` loan on `branch` (R52).
        const result = checkAutomatic([
            "item rightOf(fork: *Fork): *Tree -> fork.*.right = {",
            "    return *fork.*.right;",
            "};",
            "item touch(root: &Tree): unit = {",
            "    match &root.* {",
            "        Leaf(leafValue) => {",
            "        }",
            "        Branch(branch) => {",
            "            val right = rightOf(*branch.*.*);",
            "            branch.*.*.left = Tree.Leaf(0);",
            "            val seen = right;",
            "        }",
            "    }",
            "};",
        ]);

        expectRejection(result, "L2 stable reader", 10);
    });

    it("rejects with L2 when checking a write into the left subtree of a local fork while a reference that a function made to its right subtree is used", () => {
        // Too strict: the arrow `fork.*.right` counts as "some subtree", because a function folds the paths of a recursive type.
        const result = checkAutomatic([
            "item rightOf(fork: *Fork): *Tree -> fork.*.right = {",
            "    return *fork.*.right;",
            "};",
            "var pair = Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) };",
            "val right = rightOf(*pair);",
            "pair.left = Tree.Leaf(0);",
            "val seen = right;",
        ]);

        expectRejection(result, "L2 stable reader", 6);
    });

    it("rejects with L2 when checking a write to a target of a deeper leaf after replace took the subtree out of a summary", () => {
        // `fork.*.*` is the summary `tree.Branch.box**`. The left subtree of the first fork holds the second fork, which is
        // the summary again. So the old value holds the leaves of every fork in the summary, also the one that points at `y`.
        const declarations = ["item RTree = moving union { Leaf: *int, Branch: Box<RFork> };", "item RFork = moving structure { left: RTree; right: RTree; };"];
        const result = checkDeclarations([
            ...declarations,
            "var x = 1;",
            "var y = 2;",
            "var tree = RTree.Branch(Box(RFork { left = RTree.Branch(Box(RFork { left = RTree.Leaf(*x), right = RTree.Leaf(*y) })), right = RTree.Leaf(*x) }));",
            "match &tree {",
            "    Leaf(leaf) => {",
            "    }",
            "    Branch(fork) => {",
            "        val old = replace(&fork.*.*.left, RTree.Leaf(*x));",
            "        y = 5;",
            "        val kept = old;",
            "    }",
            "}",
        ]);

        expectRejection(result, "L2 stable reader", 11);
    });

    // R54: `fork.*.*.left` is the summary place `tree.Branch.box**.left`. It stands for the left subtree of every fork, so a
    // store into it merges with the references there (a weak update). If the store replaced them, the checker would forget
    // that the left leaf of the second fork still points at `a`, and accept the write to `a`.
    it("rejects with L2 when checking a write to a target of a deeper leaf after an assignment to a left subtree in a summary", () => {
        const result = checkDeclarations([
            ...refTreeDeclarations,
            refTreeWithDeepA,
            "match &tree {",
            "    Spot(spot) => {",
            "    }",
            "    Branch(fork) => {",
            "        fork.*.*.left = RefTree.Spot(*c);",
            "        a.x = 7;",
            ...indent(readDeepLeftLeaf),
            "    }",
            "}",
        ]);

        expectRejection(result, "L2 stable reader", 13);
    });

    it("rejects with L2 when checking a write to a target of a deeper leaf after replace of a left subtree in a summary in explicit mode", () => {
        const result = checkDeclarations([
            "explicit frees;",
            ...refTreeDeclarations,
            refTreeWithDeepA,
            "match &tree {",
            "    Spot(spot) => {",
            "    }",
            "    Branch(fork) => {",
            "        val old = replace(&fork.*.*.left, RefTree.Spot(*c));",
            "        free(old);",
            "        a.x = 7;",
            ...indent(readDeepLeftLeaf),
            "    }",
            "}",
            "free(tree);",
        ]);

        expectRejection(result, "L2 stable reader", 15);
    });

    it("rejects with L2 when checking a write to a target of the first left leaf after an assignment to a deeper left subtree", () => {
        // `inner.*.*.left` is the same summary place `tree.Branch.box**.left`, which also stands for the left leaf of the
        // first fork. That leaf still points at `a`.
        const result = checkDeclarations([
            ...refTreeDeclarations,
            "var tree = RefTree.Branch(Box(RefFork { left = RefTree.Spot(*a), right = RefTree.Branch(Box(RefFork { left = RefTree.Spot(*b), right = RefTree.Spot(*b) })) }));",
            "match &tree {",
            "    Spot(spot) => {",
            "    }",
            "    Branch(fork) => {",
            "        match &fork.*.*.right {",
            "            Spot(middle) => {",
            "            }",
            "            Branch(inner) => {",
            "                inner.*.*.left = RefTree.Spot(*c);",
            "                a.x = 7;",
            "                match fork.*.*.left {",
            "                    Spot(top) => {",
            "                        val seen = top.*.*.x;",
            "                    }",
            "                    Branch(other) => {",
            "                    }",
            "                }",
            "            }",
            "        }",
            "    }",
            "}",
        ]);

        expectRejection(result, "L2 stable reader", 17);
    });

    it("accepts the write when checking a write to a target of a deeper leaf after the last read of that leaf", () => {
        const result = checkDeclarations([
            ...refTreeDeclarations,
            refTreeWithDeepA,
            "match &tree {",
            "    Spot(spot) => {",
            "    }",
            "    Branch(fork) => {",
            "        fork.*.*.left = RefTree.Spot(*c);",
            ...indent(readDeepLeftLeaf),
            "        a.x = 7;",
            "    }",
            "}",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the writes when checking writes to every target after the last use of a tree with a replaced deep leaf in explicit mode", () => {
        const result = checkDeclarations([
            "explicit frees;",
            ...refTreeDeclarations,
            refTreeWithDeepA,
            "match &tree {",
            "    Spot(spot) => {",
            "    }",
            "    Branch(fork) => {",
            "        match &fork.*.*.right {",
            "            Spot(writtenMiddle) => {",
            "            }",
            "            Branch(writtenInner) => {",
            "                val old = replace(&writtenInner.*.*.left, RefTree.Spot(*c));",
            "                free(old);",
            "            }",
            "        }",
            ...indent(readDeepLeftLeaf),
            "    }",
            "}",
            "free(tree);",
            "a.x = 7;",
            "b.x = 8;",
            "c.x = 9;",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the sum when checking a recursive function that sums a tree", () => {
        const result = checkExplicit([
            "item sum(root: *Tree): int = {",
            "    var total = 0;",
            "    match root.* {",
            "        Leaf(leafValue) => {",
            "            total = leafValue.*;",
            "        }",
            "        Branch(fork) => {",
            "            total = sum(*fork.*.*.left) + sum(*fork.*.*.right);",
            "        }",
            "    }",
            "    return total;",
            "};",
            "var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));",
            "val result = sum(*tree);",
            "free(tree);",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("accepts the calls when checking generic functions that take a tree and a node", () => {
        const result = checkExplicit([
            "item pass<T>(^value: T): T -> value.* = {",
            "    return value;",
            "};",
            "item pick<T: Copyable>(first: T, second: T): T -> first.*, second.* = {",
            "    if ? {",
            "        return first;",
            "    }",
            "    return second;",
            "};",
            "var tree = Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Leaf(2) }));",
            "var moved = pass(^tree);",
            "free(moved);",
            "var pool = Arena();",
            "val tail = create(pool, Node { value = 2, next = Link.End(0) });",
            "val head = create(pool, Node { value = 1, next = Link.Next(tail) });",
            "val chosen = pick(head, tail);",
            "val seen = chosen.*.value;",
            "free(pool);",
        ]);

        expect(result).toEqual({ accepted: true });
    });

    it("rejects with L2 when checking a free of the arena while the result of a generic function over nodes is used", () => {
        const result = checkExplicit([
            "item pick<T: Copyable>(first: T, second: T): T -> first.*, second.* = {",
            "    return first;",
            "};",
            "var pool = Arena();",
            "val tail = create(pool, Node { value = 2, next = Link.End(0) });",
            "val head = create(pool, Node { value = 1, next = Link.Next(tail) });",
            "val chosen = pick(head, tail);",
            "free(pool);",
            "val seen = chosen.*.value;",
        ]);

        expectRejection(result, "L2 stable reader", 8);
    });

    it("rejects with R35 when checking a Copyable type argument that is a recursive moving type", () => {
        const result = checkAutomatic(["item copy<T: Copyable>(value: T): T -> value.* = {", "    return value;", "};", "val tree = Tree.Leaf(1);", "val other = copy(tree);"]);

        expectRejection(result, "types", 5);
    });

    it("rejects with a type error when checking a structure that contains itself inline", () => {
        expectRejection(checkDeclarations(["item Bad = structure { value: int; inner: Bad; };"]), "types", 1);
        expectRejection(checkDeclarations(["item Bad = union { End: int, More: Bad };"]), "types", 1);
        expectRejection(checkDeclarations(["item Outer = structure { ring: Ring; };", "item Ring = structure { loop: Loop; };", "item Loop = structure { ring: Ring; };"]), "types", 2);
    });

    it("rejects with a type error when checking a union that holds itself through a box but is not moving", () => {
        const result = checkDeclarations(["item Tree = union { Leaf: int, Branch: Box<Fork> };", "item Fork = moving structure { left: Tree; right: Tree; };"]);

        expect(result).toMatchObject({ accepted: false, law: "types", line: 1, message: expect.stringContaining("R49") });
    });

    it("rejects with a type error when checking a structure that holds a moving recursive union but is not moving", () => {
        const result = checkDeclarations(["item Tree = moving union { Leaf: int, Branch: Box<Fork> };", "item Fork = structure { left: Tree; right: Tree; };"]);

        expect(result).toMatchObject({ accepted: false, law: "types", line: 2, message: expect.stringContaining("R18") });
    });

    it("accepts the chain when checking a structure that refers to itself through a read reference and is not moving", () => {
        const result = checkAutomatic(["var pool = Arena();", "val tail = create(pool, Node { value = 2, next = Link.End(0) });", "val copy = tail.*;"]);

        expect(result).toEqual({ accepted: true });
    });
});
