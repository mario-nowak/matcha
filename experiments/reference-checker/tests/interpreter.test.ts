import { describe, expect, it } from "vitest";
import { interpret, type Violation } from "../src/interpreter.ts";
import { arenaLibrary } from "../src/library.ts";
import { parseProgram } from "../src/parser.ts";
import { checkTypes } from "../src/types.ts";

function runLines(lines: string[], choices?: boolean[]) {
    return interpret(parseProgram([...lines, ...arenaLibrary].join("\n")), choices);
}

// The type pass fills in the type arguments of generic calls.
function runCheckedLines(lines: string[], choices?: boolean[]) {
    const program = parseProgram([...lines, ...arenaLibrary].join("\n"));
    const typeResult = checkTypes(program);
    if (!typeResult.ok) {
        throw new Error(typeResult.message);
    }

    return interpret(program, choices);
}

function summarize(violations: Violation[]): { kind: Violation["kind"]; line: number }[] {
    return violations.map(({ kind, line }) => ({ kind, line }));
}

describe("interpreter", () => {
    it("reports no violations and computes the values when a read reference ends before its target is assigned", () => {
        const lines = ["var a = 1;", "val r = *a;", "val b = r.* + 1;", "a = 5;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 5], ["b", 2]]));
    });

    it("reports a shared write when the target is assigned while a read reference is still used", () => {
        const lines = ["var a = 1;", "val r = *a;", "a = 2;", "val b = r.*;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 3 }]);
    });

    it("reports a shared write when writing through a read reference", () => {
        const lines = ["var a = 1;", "val r = *a;", "r.* = 2;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 3 }]);
    });

    it("reports a unique alias when the target is read while a write reference is still used", () => {
        const lines = ["var a = 1;", "val w = &a;", "val b = a;", "w.* = 3;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 3 }]);
    });

    it("reports no violations when a reborrow is used while the original write reference is idle", () => {
        const lines = ["var a = 1;", "val w = &a;", "val v = &w.*;", "v.* = 2;", "w.* = 3;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 3]]));
    });

    it("reports a unique alias when the original write reference is used during the life of its reborrow", () => {
        const lines = ["var a = 1;", "val w = &a;", "val v = &w.*;", "w.* = 3;", "v.* = 2;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 4 }]);
    });

    it("reports a use after free and stops when a reference into a block-local is followed after the block ends", () => {
        const lines = ["var a = 1;", "var r = &a;", "{", "    var b = 2;", "    r = &b;", "}", "r.* = 3;", "a = 4;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 7 }]);
        expect(result.finalValues).toEqual(new Map([["a", 1]]));
    });

    it("reports a shared write on the reference cell when writing through it while a read reference to the reference is still used", () => {
        const lines = ["var a = 1;", "var x = &a;", "val s = *x;", "x.* = 2;", "val b = s.*.*;"];

        const result = runLines(lines);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 4 }]);
    });

    it("reports no violations when reading through a read reference to a write reference", () => {
        const lines = ["var a = 1;", "var x = &a;", "val s = *x;", "val b = s.*.*;", "x.* = 2;"];

        const result = runLines(lines);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", 2], ["b", 1]]));
    });

    it.each([
        { choices: [true], expectedValue: 2 },
        { choices: [false], expectedValue: 3 },
        { choices: [], expectedValue: 3 },
    ])("runs the branch picked by the choice when an if runs with the choices $choices", ({ choices, expectedValue }) => {
        const lines = ["var a = 1;", "if ? {", "    a = 2;", "} else {", "    a = 3;", "}"];

        const result = runLines(lines, choices);

        expect(result.violations).toEqual([]);
        expect(result.finalValues).toEqual(new Map([["a", expectedValue]]));
    });

    it("reports a use after free when a reference into a then branch local is followed after the if", () => {
        const lines = ["var a = 1;", "var r = &a;", "if ? {", "    var b = 2;", "    r = &b;", "}", "r.* = 3;"];

        const result = runLines(lines, [true]);

        expect(result.violations).toEqual([
            { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'b', which was freed at the end of the block on line 6" },
        ]);
    });

    it("reports a use after free when a reference from the previous iteration is followed", () => {
        const lines = ["var a = 1;", "var r = &a;", "while ? {", "    r.* = 3;", "    var b = 2;", "    r = &b;", "}"];

        const result = runLines(lines, [true, true]);

        expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 4 }]);
        expect(result.finalValues).toEqual(new Map([["a", 3]]));
    });

    it("reports no violations when a loop runs once and its local is not followed afterwards", () => {
        const lines = ["var a = 1;", "var r = &a;", "while ? {", "    r.* = 3;", "    var b = 2;", "    r = &b;", "}"];

        const result = runLines(lines, [true]);

        expect(result.violations).toEqual([]);
    });

    it("reports a shared write when the target is written in one iteration and read through a reference from before the loop in the next", () => {
        const lines = ["var a = 1;", "val r = *a;", "while ? {", "    if ? {", "        a = 2;", "    } else {", "        val b = r.*;", "    }", "}"];

        const result = runLines(lines, [true, true, true, false]);

        expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
    });

    it("stops a loop after 6 iterations when the choices stay true", () => {
        const lines = ["var n = 0;", "while ? {", "    n = n + 1;", "}"];

        const result = runLines(lines, Array<boolean>(20).fill(true));

        expect(result.finalValues).toEqual(new Map([["n", 6]]));
    });

    it("runs no iteration when a loop runs without choices", () => {
        const lines = ["var n = 0;", "while ? {", "    n = n + 1;", "}"];

        const result = runLines(lines);

        expect(result.finalValues).toEqual(new Map([["n", 0]]));
    });

    describe("structures", () => {
        const lineItems = ["item Point = structure { x: int; y: int; };", "item Line = structure { from: Point; to: Point; };"];
        const lineDeclaration = "var line = Line { from = Point { x = 1, y = 2 }, to = Point { x = 3, y = 4 } };";

        it("reports no violations when a sibling of the borrowed field is written", () => {
            const lines = [...lineItems, lineDeclaration, "val r = *line.from;", "line.to = Point { x = 5, y = 6 };", "val b = r.*.x;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["b", 1]]));
        });

        it("reports a shared write when a field inside the borrowed field is written", () => {
            const lines = [...lineItems, lineDeclaration, "val r = *line.from;", "line.from.x = 5;", "val b = r.*.x;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "shared-write", line: 5, message: "line 5: writes 'line.from.x' while the read reference to 'line.from' from line 4 is still used" },
            ]);
        });

        it("reports a shared write when the structure containing the borrowed field is written", () => {
            const lines = [...lineItems, lineDeclaration, "val r = *line.from;", "line = Line { from = Point { x = 5, y = 6 }, to = Point { x = 7, y = 8 } };", "val b = r.*.x;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
        });

        it("reports a unique alias when the whole structure is read while a write reference to one of its fields is still used", () => {
            const lines = [...lineItems, lineDeclaration, "val w = &line.from;", "val copy = line;", "w.*.x = 5;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 5 }]);
        });

        it("reports a shared write when a reference field of a copied structure is followed after its target was written", () => {
            const lines = ["item Holder[place] = structure { target: *int -> place; spare: int; };", "var a = 1;", "val holder = Holder { target = *a, spare = 2 };", "val copy = holder;", "a = 3;", "val b = copy.target.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
        });

        it("reports a use after free when a reference to a field of a block-local structure is followed after the block", () => {
            const lines = [...lineItems, "var outer = Point { x = 1, y = 2 };", "var r = *outer;", "{", `    ${lineDeclaration}`, "    r = *line.from;", "}", "val b = r.*.x;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 9, message: "line 9: follows a reference to 'line.from', which was freed at the end of the block on line 8" },
            ]);
        });

        it("keeps references into the fields pointing at the same sub-cells when a whole new structure value is assigned", () => {
            const lines = [...lineItems, lineDeclaration, "val r = *line.from.x;", "line = Line { from = Point { x = 5, y = 6 }, to = Point { x = 7, y = 8 } };", "val b = r.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
            expect(result.finalValues).toEqual(new Map([["b", 5]]));
        });
    });

    describe("functions", () => {
        const pointItem = "item Point = structure { x: int; y: int; };";
        const leakItem = ["item leak(source: *int): *int -> source.* = {", "    val local = source.*;", "    return *local;", "};"];

        it("reports no violations when a function returns a reference into its argument's target and it is followed after the call", () => {
            const lines = [pointItem, "item getX(point: *Point): *int -> point.*.x = {", "    return *point.*.x;", "};", "var cursor = Point { x = 1, y = 2 };", "val x = getX(*cursor);", "val b = x.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["b", 1]]));
        });

        it("reports a use after free when a function returns a reference to its own local", () => {
            const lines = [...leakItem, "var a = 1;", "val r = leak(*a);", "val b = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'local', which was freed at the end of the block on line 4" },
            ]);
        });

        it("reports a use after free when a function returns a reference to its by-value parameter", () => {
            const lines = [pointItem, "item expose(point: Point): *Point = {", "    return *point;", "};", "var cursor = Point { x = 1, y = 2 };", "val r = expose(cursor);", "val b = r.*.x;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'point', which was freed at the end of the block on line 4" },
            ]);
        });

        it("reports a shared write at the write inside the function when a function writes through its write reference parameter while the caller still uses a read reborrow", () => {
            const lines = ["item reset(^target: &int): unit = {", "    target.* = 0;", "};", "var a = 1;", "val w = &a;", "val r = *w.*;", "reset(^w);", "val b = r.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 2 }]);
            expect(result.finalValues).toEqual(new Map([["a", 0], ["b", 0]]));
        });

        it.each([
            { writtenPoint: "first", expectedViolations: [], expectedValue: 3 },
            { writtenPoint: "second", expectedViolations: [{ kind: "shared-write", line: 11 }], expectedValue: 5 },
        ])("follows the stored reference when a function stores its read reference argument into a field behind a write reference parameter and the caller then writes $writtenPoint", ({ writtenPoint, expectedViolations, expectedValue }) => {
            const lines = [
                pointItem,
                "item Selection[place] = structure { target: *Point -> place; };",
                "item select[place](^selection: &Selection[place], point: *Point -> place): unit = {",
                "    selection.*.target = point;",
                "};",
                "var first = Point { x = 1, y = 2 };",
                "var second = Point { x = 3, y = 4 };",
                "var chosen = Selection { target = *first };",
                "val handle = &chosen;",
                "select(^handle, *second);",
                `${writtenPoint} = Point { x = 5, y = 6 };`,
                "val b = chosen.target.*.x;",
            ];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual(expectedViolations);
            expect(result.finalValues).toEqual(new Map([["b", expectedValue]]));
        });

        it("reports a use after free when a reference into the local of the first of two calls to the same function is followed after both calls", () => {
            const lines = [...leakItem, "var a = 1;", "val first = leak(*a);", "val second = leak(*a);", "val b = first.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 8 }]);
        });

        it("gives each recursive call its own cells when a function reads its parameter after the nested call returns", () => {
            const lines = [
                "item countDown(depth: int): int = {",
                "    var total = depth;",
                "    if ? {",
                "        total = total + countDown(depth + 10);",
                "    }",
                "    return total + depth;",
                "};",
                "val result = countDown(1);",
            ];

            const result = runLines(lines, [true, true, false]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["result", 66]]));
        });

        it("stops without a violation when calls nest deeper than 64", () => {
            const lines = ["item recurse(depth: int): int = {", "    return recurse(depth + 1);", "};", "var a = 1;", "val b = recurse(a);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1]]));
        });
    });

    describe("boxes", () => {
        const holderItem = "item Holder = moving structure { inner: Box<int>; };";

        it("reports no violations when a box value is written and read through the box", () => {
            const lines = ["item Point = structure { x: int; y: int; };", "var b = Box(Point { x = 1, y = 2 });", "b.*.x = 5;", "val c = b.*.x;", "val d = b.*.y;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 5], ["d", 2]]));
        });

        it("reports a use after free when a reference into a box value is followed after the block of the box ends", () => {
            const lines = ["var a = 1;", "var r = *a;", "{", "    val b = Box(2);", "    r = *b.*;", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'box 1 from line 4', which was freed with the box in 'b' at the end of the block on line 6" },
            ]);
        });

        it("reports a use after free when a reference made before a box was moved is followed after the block of the new owner ends", () => {
            const lines = ["var a = 1;", "var r = *a;", "val b = Box(2);", "r = *b.*;", "{", "    val c = b;", "}", "val d = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 8, message: "line 8: follows a reference to 'box 1 from line 3', which was freed with the box in 'c' at the end of the block on line 7" },
            ]);
        });

        it("reports no violations when a reference made before a box was moved is followed while the new owner lives", () => {
            const lines = ["val b = Box(2);", "val r = *b.*;", "val c = b;", "val d = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["d", 2]]));
        });

        it("reports a use after move and stops when a box is followed after it was moved", () => {
            const lines = ["val b = Box(1);", "val c = b;", "val d = b.*;", "val e = 2;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 3, message: "line 3: follows the box in 'b', which was moved out on line 2" }]);
            expect(result.finalValues).toEqual(new Map());
        });

        it("reports a use after move when a box is moved again after it was moved", () => {
            const lines = ["val b = Box(1);", "val c = b;", "val d = b;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 3, message: "line 3: reads the box in 'b', which was moved out on line 2" }]);
        });

        it("reports a use after move when a box is followed after it was passed to a moving parameter", () => {
            const lines = ["item consume(^owned: Box<int>): unit = {", "};", "val b = Box(1);", "consume(^b);", "val c = b.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-move", line: 5 }]);
        });

        it("reports no violations when the caller follows the box that a function returns from its moving parameter", () => {
            const lines = ["item passOn(^owned: Box<int>): Box<int> = {", "    return owned;", "};", "val b = Box(1);", "val c = passOn(^b);", "val d = c.* + 1;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["d", 2]]));
        });

        it("reports a use after free when a reference into the old box value is followed after the box is reassigned", () => {
            const lines = ["var b = Box(1);", "val r = *b.*;", "b = Box(2);", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 4, message: "line 4: follows a reference to 'box 1 from line 1', which was freed with the box in 'b' when 'b' was overwritten on line 3" },
            ]);
        });

        it("reports no violations when a box is reassigned after it was moved and then followed", () => {
            const lines = ["var b = Box(1);", "val c = b;", "b = Box(2);", "val d = b.* + c.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["d", 3]]));
        });

        it("reports a use after free when a reference into a box in a structure field is followed after the block of the structure ends", () => {
            const lines = [holderItem, "var a = 1;", "var r = *a;", "{", "    val holder = Holder { inner = Box(3) };", "    r = *holder.inner.*;", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 8, message: "line 8: follows a reference to 'box 1 from line 5', which was freed with the box in 'holder.inner' at the end of the block on line 7" },
            ]);
        });

        it("reports no violations when a box moved out of a structure field is followed after the block of the structure ends", () => {
            const lines = [holderItem, "var a = 1;", "var r = *a;", "var kept = Box(0);", "{", "    val holder = Holder { inner = Box(3) };", "    r = *holder.inner.*;", "    kept = holder.inner;", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1], ["c", 3]]));
        });

        it("reports a use after move when a box in a structure field is followed after the whole structure was moved", () => {
            const lines = [holderItem, "val holder = Holder { inner = Box(3) };", "val moved = holder;", "val c = holder.inner.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 4, message: "line 4: follows the box in 'holder.inner', which was moved out on line 3" }]);
        });

        it("reports a use after free when a reference into a box inside a box is followed after the outer box is dropped", () => {
            const lines = ["var a = 1;", "var r = *a;", "{", "    val outer = Box(Box(4));", "    r = *outer.*.*;", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 7, message: "line 7: follows a reference to 'box 2 from line 4', which was freed with the box in 'box 1 from line 4' at the end of the block on line 6" },
            ]);
        });
    });

    describe("lists", () => {
        it("reports no violations when an element is read through a read slice", () => {
            const lines = ["var list = List(1, 2);", "val slice = items(list);", "val a = slice[0];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1]]));
        });

        it("reports a use after free when a slice is indexed after the list grew", () => {
            const lines = ["var list = List(1, 2);", "val slice = items(list);", "append(list, 3);", "val a = slice[0];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 4, message: "line 4: follows a slice of 'buffer 1 from line 1', which was freed when 'list' grew on line 3" }]);
        });

        it("reports a use after free when a reference to an element is followed after the list grew", () => {
            const lines = ["var list = List(1, 2);", "val slice = items(list);", "val first = *slice[0];", "append(list, 3);", "val a = first.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 5 }]);
        });

        it("reports no violations and keeps the elements when a slice is taken after the list grew", () => {
            const lines = ["var list = List(1, 2);", "append(list, 3);", "val slice = items(list);", "val a = slice[0];", "val c = slice[2];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1], ["c", 3]]));
        });

        it("reports a shared write when a write slice writes an element while a read slice of the same list is still used", () => {
            const lines = ["var list = List(1, 2);", "val reader = items(list);", "val writer = mutableItems(list);", "writer[0] = 5;", "val a = reader[0];"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([
                { kind: "shared-write", line: 3 },
                { kind: "shared-write", line: 4 },
            ]);
        });

        it("reports no violations when a write slice writes an element through the list after a read slice is no longer used", () => {
            const lines = ["var list = List(1, 2);", "val reader = items(list);", "val a = reader[1];", "val writer = mutableItems(list);", "writer[0] = 5;", "val check = items(list);", "val b = check[0];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 2], ["b", 5]]));
        });

        it("reports no violations and changes every element when a for loop writes through the binding of a write slice", () => {
            const lines = ["var list = List(1, 2, 3);", "for element in mutableItems(list) {", "    element.* = element.* + 10;", "}", "val check = items(list);", "val a = check[0];", "val b = check[1];", "val c = check[2];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 11], ["b", 12], ["c", 13]]));
        });

        it("reports a use after free when a for loop body appends to the list it iterates", () => {
            const lines = ["var list = List(1, 2);", "for element in items(list) {", "    append(list, 3);", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 2, message: "line 2: follows a slice of 'buffer 1 from line 1', which was freed when 'list' grew on line 3" }]);
        });

        it("reports a use after free when the binding is followed after the for loop body appended to the list", () => {
            const lines = ["var list = List(1, 2);", "for element in items(list) {", "    append(list, 3);", "    val a = element.*;", "}"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 4 }]);
        });

        it("reports a use after free when the binding is followed after the for loop body overwrote the list", () => {
            const lines = ["var list = List(1, 2);", "val other = List(7);", "for element in items(list) {", "    list = other;", "    val a = element.*;", "}"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 5 }]);
        });

        it("reports a use after move when a list is used after it was moved into a new name", () => {
            const lines = ["var list = List(1, 2);", "val moved = list;", "val slice = items(list);", "val a = 1;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 3, message: "line 3: uses the list in 'list', which was moved out on line 2" }]);
        });

        it("reports no violations when a slice taken before a list was moved is indexed while the new owner lives", () => {
            const lines = ["var list = List(1, 2);", "val slice = items(list);", "val moved = list;", "val a = slice[1];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 2]]));
        });

        it("reports a use after free when a slice is indexed after the block of the list ends", () => {
            const lines = ["var outer = List(0);", "var slice = items(outer);", "{", "    val list = List(1, 2);", "    slice = items(list);", "}", "val a = slice[0];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 7, message: "line 7: follows a slice of 'buffer 2 from line 4', which was freed with the list in 'list' at the end of the block on line 6" }]);
        });

        it("reports a use after free when a reference into a box inside a list element is followed after the list is overwritten", () => {
            const lines = ["var list = List(Box(1));", "val slice = items(list);", "val inner = *slice[0].*;", "list = List(Box(2));", "val a = inner.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 5, message: "line 5: follows a reference to 'box 1 from line 1', which was freed with the box in 'buffer 1 from line 1[0]' when 'list' was overwritten on line 4" },
            ]);
        });

        it("reports no violations when a reference into a box element is followed after the list grew", () => {
            const lines = ["var list = List(Box(1));", "val slice = items(list);", "val inner = *slice[0].*;", "append(list, Box(2));", "val a = inner.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1]]));
        });

        it("stops without a violation when an index is out of range", () => {
            const lines = ["var list = List(1, 2);", "val slice = items(list);", "val a = slice[2];", "val b = 3;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map());
        });
    });

    describe("closures", () => {
        it("reports no violations and computes the result when a closure that reads a captured int is called later", () => {
            const lines = ["var base = 10;", "val addBase = (n: int) => base + n;", "val unrelated = 1;", "val sum = addBase(5);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["base", 10], ["unrelated", 1], ["sum", 15]]));
        });

        it("reports no violations and changes the captured name when a closure that writes it is called twice", () => {
            const lines = ["var total = 0;", "var add = (amount: int) => { total = total + amount; };", "add(2);", "add(3);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 5]]));
        });

        it("reports a shared write when a captured name is written before the closure is called", () => {
            const lines = ["var x = 1;", "val readX = () => x;", "x = 2;", "val y = readX();"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 3 }]);
            expect(result.finalValues).toEqual(new Map([["x", 2], ["y", 2]]));
        });

        it("reports a unique alias when a name captured for writing is read directly before the closure is called", () => {
            const lines = ["var x = 1;", "var bump = () => { x = x + 1; };", "val y = x;", "bump();"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 3 }]);
        });

        it("reports a use after free at the closure when a closure that captures a block local is called after the block", () => {
            const lines = ["var a = 0;", "var readLocal = () => a;", "{", "    var b = 1;", "    readLocal = () => b;", "}", "val c = readLocal();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 5, message: "line 5: follows the capture of 'b', which was freed at the end of the block on line 6" }]);
        });

        it("reports a use after move when a box moved into a closure is followed outside", () => {
            const lines = ["val b = Box(5);", "val readBox = [^b] () => b.* + 1;", "val c = b.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 3, message: "line 3: follows the box in 'b', which was moved out on line 2" }]);
        });

        it("reports no violations when a closure follows the box it moved in", () => {
            const lines = ["val b = Box(5);", "val readBox = [^b] () => b.* + 1;", "val c = readBox();", "val d = readBox();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 6], ["d", 6]]));
        });

        it("reports a use after free when a reference into a box a closure owns is followed after the closure is dropped", () => {
            const lines = ["var a = 1;", "var r = *a;", "{", "    val b = Box(2);", "    val peek = [^b] () => *b.*;", "    r = peek();", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 8, message: "line 8: follows a reference to 'box 1 from line 4', which was freed with the box in 'b in the closure from line 5' at the end of the block on line 7" },
            ]);
        });

        it("reports a use after move when an owning closure is called after it was moved", () => {
            const lines = ["val b = Box(1);", "val readBox = [^b] () => b.*;", "val moved = readBox;", "val c = readBox();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 4, message: "line 4: calls the closure in 'readBox', which was moved out on line 3" }]);
        });

        it("reports no violations and changes the captured name when a closure is passed by reference to a function that calls it", () => {
            const lines = ["item applyFive(action: &(int) => unit): unit = {", "    action(5);", "};", "var total = 0;", "var add = (amount: int) => { total = total + amount; };", "applyFive(&add);", "applyFive(&add);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 10]]));
        });

        it("reports a unique alias and a shared write when a function gets a read reference to a name that the closure it calls through a reference writes", () => {
            const lines = [
                "item applyAndRead(action: &(int) => unit, source: *int): int = {",
                "    action(5);",
                "    return source.*;",
                "};",
                "var total = 0;",
                "var add = (amount: int) => { total = total + amount; };",
                "val after = applyAndRead(&add, *total);",
                "add(1);",
            ];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([
                { kind: "unique-alias", line: 7 },
                { kind: "shared-write", line: 6 },
                { kind: "unique-alias", line: 3 },
            ]);
        });
    });

    describe("closures capture places", () => {
        const statsLines = ["item Stats = structure { hits: int; misses: int; };", "var stats = Stats { hits = 0, misses = 0 };"];

        it("reports no violations and changes both fields when two closures that write different fields of one structure are called in turn", () => {
            const lines = [
                ...statsLines,
                "var countHit = () => { stats.hits = stats.hits + 1; };",
                "var countMiss = () => { stats.misses = stats.misses + 1; };",
                "countHit();",
                "countMiss();",
                "countHit();",
                "val hits = stats.hits;",
                "val misses = stats.misses;",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["hits", 2], ["misses", 1]]));
        });

        it("reports no violations and changes the target when a closure writes through a captured write reference held by a val", () => {
            const lines = ["var total = 0;", "val counter = &total;", "var add = (n: int) => { counter.* = counter.* + n; };", "add(2);", "add(3);", "val after = counter.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 5], ["after", 5]]));
        });

        it("writes the old target when a closure that captured a dereferenced reference is called after the reference got a new target", () => {
            const lines = ["var first = 0;", "var second = 0;", "var counter = &first;", "var bump = () => { counter.* = counter.* + 1; };", "counter = &second;", "bump();", "bump();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["first", 2], ["second", 0]]));
        });

        it("reports a shared write when a closure captures a field for writing while a read reference to that field is still used", () => {
            const lines = [...statsLines, "val seen = *stats.hits;", "var countHit = () => {", "    stats.hits = stats.hits + 1;", "};", "countHit();", "val before = seen.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "shared-write", line: 4, message: "line 4: writes 'stats.hits' while the read reference to 'stats.hits' from line 3 is still used" },
                { kind: "shared-write", line: 5, message: "line 5: writes 'stats.hits' while the read reference to 'stats.hits' from line 3 is still used" },
            ]);
        });
    });

    describe("generics", () => {
        const firstLines = ["item first<T: Copyable>(items: []T): T = {", "    return items[0];", "};"];

        it("returns the first int when calling a generic function with an int type argument", () => {
            const lines = [...firstLines, "var list = List(1, 2);", "val a = first(items(list));"];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["a", 1]]));
        });

        it("returns the first structure when calling a generic function with a structure type argument", () => {
            const lines = ["item Point = structure { x: int; y: int; };", ...firstLines, "var list = List(Point { x = 1, y = 2 }, Point { x = 3, y = 4 });", "val point = first(items(list));", "val x = point.x;", "val y = point.y;"];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["x", 1], ["y", 2]]));
        });

        it("returns the first reference when calling a generic function with a reference type argument", () => {
            const lines = [
                "item Point = structure { x: int; y: int; };",
                ...firstLines,
                "var a = Point { x = 1, y = 2 };",
                "var b = Point { x = 3, y = 4 };",
                "var list = List(*a, *b);",
                "val chosen = first(items(list));",
                "val x = chosen.*.x;",
            ];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["x", 1]]));
        });

        const pickLines = ["item pick<T>(a: *T, b: *T): *T -> a.*, b.* = {", "    return a;", "};"];

        it("reports no violations when the target that a generic function did not return is written before reading through the result", () => {
            const lines = [...pickLines, "var x = 1;", "var y = 2;", "val chosen = pick(*x, *y);", "y = 5;", "val value = chosen.*;"];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["x", 1], ["y", 5], ["value", 1]]));
        });

        it("reports a shared write when the target that a generic function returned is written before reading through the result", () => {
            const lines = [...pickLines, "var x = 1;", "var y = 2;", "val chosen = pick(*x, *y);", "x = 5;", "val value = chosen.*;"];

            const result = runCheckedLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 7 }]);
        });

        const keepLines = ["item keep<T>(list: &List<T>, ^value: T): unit = {", "    append(list.*, value);", "};"];

        it("reports no violations and keeps the box in the list when a generic function moves a box argument into a list", () => {
            const lines = [...keepLines, "var boxes = List(Box(1));", "val box = Box(2);", "keep(&boxes, ^box);", "val check = items(boxes);", "val kept = check[1].*;"];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["kept", 2]]));
        });

        it("reports a use after move when a box is used after a generic function moved it into a list", () => {
            const lines = [...keepLines, "var boxes = List(Box(1));", "val box = Box(2);", "keep(&boxes, ^box);", "val kept = box.*;"];

            const result = runCheckedLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-move", line: 7, message: "line 7: follows the box in 'box', which was moved out on line 6" }]);
        });
    });

    describe("explicit frees and files", () => {
        it("reports a leak at the end of the block when a box is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "{", "    val b = Box(1);", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 4, message: "line 4: 'b' still owns 'box 1 from line 3' at the end of the block on line 4" }]);
        });

        it("reports no violations when a box is freed before the end of its block in explicit mode", () => {
            const lines = ["explicit frees;", "{", "    val b = Box(1);", "    free(b);", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
        });

        it("reports a leak at the end of the program when a top-level list is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "val numbers = List(1, 2);", "val a = 1;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 3 }]);
        });

        it("reports a leak at the end of the function when a moving parameter is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "item keep(^owned: Box<int>): unit = {", "};", "val b = Box(1);", "keep(^b);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 3 }]);
        });

        it("reports a leak when a box is overwritten in explicit mode", () => {
            const lines = ["explicit frees;", "var b = Box(1);", "b = Box(2);", "free(b);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 3, message: "line 3: 'b' still owns 'box 1 from line 2' when 'b' was overwritten on line 3" }]);
        });

        it("reports a leak when an expression statement drops the old box that replace gives back in explicit mode", () => {
            const lines = ["explicit frees;", "var b = Box(1);", "replace(&b, Box(2));", "free(b);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 3 }]);
        });

        it("reports a leak when an expression statement drops a box that a function returns in explicit mode", () => {
            const lines = ["explicit frees;", "item make(): Box<int> = {", "    return Box(1);", "};", "make();"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 5 }]);
        });

        it("reports a leak when an owning closure is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "val b = Box(5);", "val readBox = [^b] () => b.*;", "val c = readBox();"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 4 }]);
        });

        it("reports no violations when free frees a list of boxes and the boxes in it in explicit mode", () => {
            const lines = ["explicit frees;", "val boxes = List(Box(1), Box(2));", "free(boxes);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
        });

        it("reports a use after free when a reference into a box in a list is followed after the list is freed", () => {
            const lines = ["explicit frees;", "var boxes = List(Box(1));", "val slice = items(boxes);", "val inner = *slice[0].*;", "free(boxes);", "val c = inner.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 6, message: "line 6: follows a reference to 'box 1 from line 2', which was freed with the box in 'buffer 1 from line 2[0]' when 'boxes' was freed on line 5" },
            ]);
        });

        it("reports a use after move when a box is used after it was freed", () => {
            const lines = ["explicit frees;", "val b = Box(1);", "free(b);", "val c = b.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-move", line: 4 }]);
        });

        it("reports no violations when a box goes out of scope without free in automatic mode", () => {
            const lines = ["{", "    val b = Box(1);", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
        });

        it("reports no violations and reads the size when a file is opened, read and closed", () => {
            const lines = ["val f = open();", "val n = size(f);", "close(f);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["n", 0]]));
        });

        it("reports a leak at the end of the block when a file is still open in automatic mode", () => {
            const lines = ["{", "    val f = open();", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 3, message: "line 3: the file 'file 1 from line 2' in 'f' is still open at the end of the block on line 3" }]);
        });

        it("reports a leak when an open file is overwritten in automatic mode", () => {
            const lines = ["var f = open();", "f = open();", "close(f);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 2 }]);
        });

        it("reports a leak when an expression statement drops an open file in automatic mode", () => {
            const lines = ["open();"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 1 }]);
        });

        it("reports a leak when a list that holds an open file is freed at the end of its block in automatic mode", () => {
            const lines = ["{", "    val files = List(open());", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "leak", line: 3, message: "line 3: the file 'file 1 from line 2' in 'buffer 1 from line 2[0]' is still open at the end of the block on line 3" },
            ]);
        });

        it("reports a leak when free frees a list that holds an open file in explicit mode", () => {
            const lines = ["explicit frees;", "val files = List(open());", "free(files);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 3 }]);
        });

        it("reports a use after free when a file is read after it was closed", () => {
            const lines = ["val f = open();", "close(f);", "val n = size(f);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 3, message: "line 3: reads the file in 'f', but 'file 1 from line 1' was closed on line 2" }]);
        });

        it("reports a use after free when a file is closed twice", () => {
            const lines = ["val f = open();", "close(f);", "close(f);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 3 }]);
        });

        it("reports a use after free when a closed file is read through a reference", () => {
            const lines = ["val f = open();", "val r = *f;", "close(f);", "val n = size(r.*);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 4 }]);
        });

        it("reports no violations when a deferred close runs after the return value is evaluated", () => {
            const lines = ["item readSize(): int = {", "    val f = open();", "    defer close(f);", "    return size(f);", "};", "val n = readSize();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["n", 0]]));
        });

        it("reports a use after free at the earlier defer when two deferred closes of one file run in reverse order", () => {
            const lines = ["val f = open();", "defer close(f);", "defer close(f);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 2 }]);
        });

        it("reports no violations when a deferred free runs at the end of each loop iteration in explicit mode", () => {
            const lines = ["explicit frees;", "while ? {", "    val b = Box(1);", "    defer free(b);", "}"];

            const result = runLines(lines, [true, true, false]);

            expect(result.violations).toEqual([]);
        });

        it("reports a leak when the defer that frees a box is never reached in explicit mode", () => {
            const lines = ["explicit frees;", "val b = Box(1);", "if ? {", "    defer free(b);", "}"];

            const result = runLines(lines, [false]);

            expect(summarize(result.violations)).toEqual([{ kind: "leak", line: 5 }]);
        });

        it("reports a use after move when the deferred free runs after the box was returned in explicit mode", () => {
            const lines = ["explicit frees;", "item make(): Box<int> = {", "    val b = Box(1);", "    defer free(b);", "    return b;", "};", "val c = make();", "free(c);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-move", line: 4 }]);
        });

        it("reports no violations and moves each element into the binding when draining a list of boxes in explicit mode", () => {
            const lines = ["explicit frees;", "var boxes = List(Box(1), Box(2));", "var total = 0;", "for b in drain(boxes) {", "    total = total + b.*;", "    free(b);", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 3]]));
        });

        it("reports a leak at the end of each iteration when the binding of a drain loop is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "var boxes = List(Box(1), Box(2));", "for b in drain(boxes) {", "}"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([
                { kind: "leak", line: 4 },
                { kind: "leak", line: 4 },
            ]);
        });

        it("reports a leak when the binding of a drain loop over files is not closed in its iteration", () => {
            const lines = ["var files = List(open(), open());", "for f in drain(files) {", "    if ? {", "        close(f);", "    }", "}"];

            const result = runLines(lines, [true, false]);

            expect(result.violations).toEqual([{ kind: "leak", line: 6, message: "line 6: the file 'file 2 from line 1' in 'f' is still open at the end of the iteration on line 6" }]);
        });

        it("reports a use after move when a list is used after it was drained", () => {
            const lines = ["var numbers = List(1, 2);", "for n in drain(numbers) {", "}", "val slice = items(numbers);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-move", line: 4 }]);
        });

        it("reports a use after free when a slice of a drained list is followed after the loop", () => {
            const lines = ["var numbers = List(1, 2);", "val slice = items(numbers);", "for n in drain(numbers) {", "}", "val a = slice[0];"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 5, message: "line 5: follows a slice of 'buffer 1 from line 1', which was freed when the drain on line 3 ended" }]);
        });

        it("reports no violations and gives back the old box when replace writes a new box", () => {
            const lines = ["explicit frees;", "var b = Box(1);", "val r = *b.*;", "val old = replace(&b, Box(2));", "val c = r.*;", "val d = old.*;", "val e = b.*;", "free(old);", "free(b);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 1], ["d", 1], ["e", 2]]));
        });

        it("reports a use after free when a reference into the box that replace gave back is followed after the result was dropped in automatic mode", () => {
            const lines = ["var b = Box(1);", "val r = *b.*;", "replace(&b, Box(2));", "val c = r.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 4 }]);
        });
    });

    describe("arenas", () => {
        it("reports no violations when two write references to different arena cells are used at the same time", () => {
            const lines = ["val a = Arena { used = 0 };", "val p = createMutable(*a, 1);", "val q = createMutable(*a, 2);", "p.* = 3;", "q.* = 4;", "p.* = p.* + q.*;", "val x = p.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["x", 7]]));
        });

        it("reports a shared write when an arena cell is written through its write reference while a read reborrow of it is still used", () => {
            const lines = ["val a = Arena { used = 0 };", "val p = createMutable(*a, 1);", "val r = *p.*;", "val y = r.*;", "p.* = 2;", "val z = r.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 5 }]);
        });

        it("reports no violations when a reference into an arena cell is followed after the arena was moved", () => {
            const lines = ["val a = Arena { used = 0 };", "val r = create(*a, 5);", "val b = a;", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 5]]));
        });

        it("reports no violations when a function creates a cell through a read reference to the arena", () => {
            const lines = ["item make(a: *Arena): *int -> new a.* = {", "    return create(*a.*, 7);", "};", "val arena = Arena { used = 0 };", "val r = make(*arena);", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 7]]));
        });

        it("reports a use after free when a reference into an arena cell is followed after the arena was freed", () => {
            const lines = ["explicit frees;", "val a = Arena { used = 0 };", "val r = create(*a, 5);", "free(a);", "val c = r.*;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 5, message: "line 5: follows a reference to 'region 1 from line 2[0]', which was freed with the hidden places in 'a' when 'a' was freed on line 4" },
            ]);
        });

        it("reports a use after free when a reference into an arena cell is followed after the block of the arena ends in automatic mode", () => {
            const lines = ["var x = 0;", "var r = *x;", "{", "    val a = Arena { used = 0 };", "    r = create(*a, 5);", "}", "val c = r.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 7 }]);
        });

        it("reports a use after free when a reference into a box in an arena cell is followed after the arena was freed", () => {
            const lines = ["explicit frees;", "val a = Arena { used = 0 };", "val cell = create(*a, Box(1));", "val inner = *cell.*.*;", "free(a);", "val c = inner.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 6 }]);
        });

        it("reports a leak at the end of the program when an arena is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "val a = Arena { used = 0 };", "val r = create(*a, 5);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 3, message: "line 3: 'a' still owns 'region 1 from line 2' at the end of the program on line 3" }]);
        });

        it("reports a use after move when creating in an arena after it was freed", () => {
            const lines = ["explicit frees;", "val a = Arena { used = 0 };", "free(a);", "val r = create(*a, 5);"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-move", line: 4 }]);
        });
    });

    describe("early exits and errors", () => {
        it("runs the defer statements but not the errdefer statements when a function returns early", () => {
            const lines = ["explicit frees;", "item work(): unit = {", "    val f = open();", "    defer close(f);", "    errdefer close(f);", "    if ? {", "        return;", "    }", "};", "work();"];

            const result = runLines(lines, [true]);

            expect(result.violations).toEqual([]);
        });

        it("runs the errdefer statements and the defer statements in reverse order of registration when a function fails", () => {
            const lines = ["explicit frees;", "item work(): unit ! = {", "    val f = open();", "    defer close(f);", "    errdefer close(f);", "    fail;", "};", "val done = try work();"];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 4, message: "line 4: closes the file in 'f', but 'file 1 from line 3' was closed on line 5" },
            ]);
        });

        it("reports a leak at the return when a function returns early before freeing a box in explicit mode", () => {
            const lines = ["explicit frees;", "item work(): int = {", "    val b = Box(1);", "    if ? {", "        return 0;", "    }", "    free(b);", "    return 1;", "};", "val x = work();"];

            const result = runLines(lines, [true]);

            expect(result.violations).toEqual([{ kind: "leak", line: 5, message: "line 5: 'b' still owns 'box 1 from line 3' at the return on line 5" }]);
            expect(result.finalValues).toEqual(new Map([["x", 0]]));
        });

        it("reports no violations when a function takes the path past its early return in explicit mode", () => {
            const lines = ["explicit frees;", "item work(): int = {", "    val b = Box(1);", "    if ? {", "        return 0;", "    }", "    free(b);", "    return 1;", "};", "val x = work();"];

            const result = runLines(lines, [false]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["x", 1]]));
        });

        it("reports a use after free when the reference that an early return gives back points at a local of the function", () => {
            const lines = ["var a = 1;", "item pick(r: *int): *int = {", "    val x = 7;", "    if ? {", "        return *x;", "    }", "    return r;", "};", "val p = pick(*a);", "val c = p.*;"];

            const result = runLines(lines, [true]);

            expect(summarize(result.violations)).toEqual([{ kind: "use-after-free", line: 10 }]);
        });

        it("returns early from a closure body", () => {
            const lines = ["val choose = (x: int) => {", "    if ? {", "        return x;", "    }", "    return 0;", "};", "val y = choose(4);"];

            const result = runLines(lines, [true]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["y", 4]]));
        });

        it("stops the loop and leaves every enclosing block when a try inside a loop fails", () => {
            const lines = [
                "explicit frees;",
                "item check(): unit ! = {",
                "    if ? {",
                "        fail;",
                "    }",
                "};",
                "item run(): unit ! = {",
                "    val b = Box(1);",
                "    errdefer free(b);",
                "    while ? {",
                "        val c = Box(2);",
                "        val checked = try check();",
                "    }",
                "    free(b);",
                "};",
                "val done = try run();",
                "val after = 1;",
            ];

            const result = runLines(lines, [true, false, true, true, true, false]);

            expect(result.violations).toEqual([
                { kind: "leak", line: 13, message: "line 13: 'c' still owns 'box 2 from line 11' at the end of the block on line 13" },
                { kind: "leak", line: 12, message: "line 12: 'c' still owns 'box 3 from line 11' at the error on line 12" },
            ]);
            expect(result.finalValues).toEqual(new Map());
        });

        it("leaves the enclosing blocks and ends the program when fail runs at the top level", () => {
            const lines = ["explicit frees;", "val x = 5;", "val b = Box(1);", "errdefer free(b);", "{", "    val c = Box(2);", "    if ? {", "        fail;", "    }", "    free(c);", "}", "val after = 1;", "free(b);"];

            const result = runLines(lines, [true]);

            expect(result.violations).toEqual([{ kind: "leak", line: 8, message: "line 8: 'c' still owns 'box 2 from line 6' at the error on line 8" }]);
            expect(result.finalValues).toEqual(new Map([["x", 5]]));
        });

        it("ends an argument passed with ^ in the callee when the callee fails", () => {
            const lines = [
                "explicit frees;",
                "item consume(^b: Box<int>): unit ! = {",
                "    if ? {",
                "        fail;",
                "    }",
                "    free(b);",
                "};",
                "item run(): unit ! = {",
                "    val b = Box(1);",
                "    val consumed = try consume(^b);",
                "};",
                "val done = try run();",
            ];

            const result = runLines(lines, [true]);

            expect(result.violations).toEqual([{ kind: "leak", line: 4, message: "line 4: 'b' still owns 'box 1 from line 9' at the error on line 4" }]);
        });

        it("reports a leak of an argument that was already evaluated when a later argument fails in explicit mode", () => {
            const lines = ["explicit frees;", "item boom(): int ! = {", "    fail;", "};", "item take(^b: Box<int>, n: int): unit = {", "    free(b);", "};", "take(^Box(1), try boom());"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 8, message: "line 8: 'a temporary on line 8' still owns 'box 1 from line 8' at the error on line 8" }]);
        });

        it("reports a leak of the elements not yet drained when a return leaves a drain loop in explicit mode", () => {
            const lines = [
                "explicit frees;",
                "item first(^items: List<Box<int>>): int = {",
                "    for b in drain(items) {",
                "        free(b);",
                "        return 1;",
                "    }",
                "    return 0;",
                "};",
                "val n = first(^List(Box(1), Box(2)));",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 5, message: "line 5: 'buffer 1 from line 9[1]' still owns 'box 2 from line 9' at the return on line 5" }]);
            expect(result.finalValues).toEqual(new Map([["n", 1]]));
        });
    });

    describe("unions", () => {
        it("runs the arm of the active case with a reference to its payload", () => {
            const lines = ["item Shape = union { Circle: int, Square: int };", "val s = Shape.Square(4);", "var area = 0;", "match s {", "    Circle(c) => {", "        area = c.*;", "    }", "    Square(q) => {", "        area = q.* + q.*;", "    }", "}"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["area", 8]]));
        });

        it("reports no violations and changes the payload when it is written through the binding of match &", () => {
            const lines = [
                "item Shape = union { Circle: int, Square: int };",
                "var s = Shape.Circle(1);",
                "match &s {",
                "    Circle(c) => {",
                "        c.* = 5;",
                "    }",
                "    Square(q) => {",
                "    }",
                "}",
                "var r = 0;",
                "match s {",
                "    Circle(c) => {",
                "        r = c.*;",
                "    }",
                "    Square(q) => {",
                "    }",
                "}",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["r", 5]]));
        });

        it("reports a unique alias when the union is read while the binding of match & is still used", () => {
            const lines = ["item Shape = union { Circle: int, Square: int };", "var s = Shape.Circle(1);", "match &s {", "    Circle(c) => {", "        val copy = s;", "        c.* = 5;", "    }", "    Square(q) => {", "    }", "}"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "unique-alias", line: 5 }]);
        });

        it("reports a shared write when the payload is written through the binding of match & while a read reference to the union is still used", () => {
            const lines = ["item Shape = union { Circle: int, Square: int };", "var s = Shape.Circle(1);", "val whole = *s;", "match &s {", "    Circle(c) => {", "    }", "    Square(q) => {", "    }", "}", "val t = whole.*;"];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 4 }]);
        });

        it("reports a use after free when a payload reference is followed after the union got another case", () => {
            const lines = [
                "item Shape = union { Circle: int, Spot: int };",
                "var s = Shape.Circle(1);",
                "var x = 0;",
                "var p = *x;",
                "match s {",
                "    Circle(c) => {",
                "        p = c;",
                "    }",
                "    Spot(d) => {",
                "    }",
                "}",
                "s = Shape.Spot(2);",
                "val v = p.*;",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "use-after-free", line: 13, message: "line 13: follows a reference to 's.Circle', which was freed when 's' got another case on line 12" }]);
        });

        it("reports a shared write when a union keeps its case while a payload reference is still used", () => {
            const lines = [
                "item Shape = union { Circle: int, Spot: int };",
                "var s = Shape.Circle(1);",
                "var x = 0;",
                "var p = *x;",
                "match s {",
                "    Circle(c) => {",
                "        p = c;",
                "    }",
                "    Spot(d) => {",
                "    }",
                "}",
                "s = Shape.Circle(2);",
                "val v = p.*;",
            ];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 12 }]);
            expect(result.finalValues).toEqual(new Map([["x", 0], ["v", 2]]));
        });

        it("reports a leak when a union with a box payload gets another case in explicit mode", () => {
            const lines = ["explicit frees;", "item Holder = moving union { Empty: int, Full: Box<int> };", "var h = Holder.Full(Box(1));", "h = Holder.Empty(0);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 4, message: "line 4: 'h.Full' still owns 'box 1 from line 3' when 'h' was overwritten on line 4" }]);
        });

        it("reports a use after free when a reference into the box payload is followed after the union got another case in automatic mode", () => {
            const lines = [
                "item Holder = moving union { Empty: int, Full: Box<int> };",
                "var h = Holder.Full(Box(1));",
                "var x = 0;",
                "var p = *x;",
                "match h {",
                "    Empty(e) => {",
                "    }",
                "    Full(b) => {",
                "        p = *b.*.*;",
                "    }",
                "}",
                "h = Holder.Empty(0);",
                "val v = p.*;",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 13, message: "line 13: follows a reference to 'box 1 from line 2', which was freed with the box in 'h.Full' when 'h' was overwritten on line 12" },
            ]);
        });

        it("reports no violations when the payload of a union is freed in explicit mode", () => {
            const lines = ["explicit frees;", "item Holder = moving union { Empty: int, Full: Box<int> };", "val h = Holder.Full(Box(1));", "free(h);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
        });

        it("reports a leak at the end of the program when the payload of a union is not freed in explicit mode", () => {
            const lines = ["explicit frees;", "item Holder = moving union { Empty: int, Full: Box<int> };", "val h = Holder.Full(Box(1));"];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 3, message: "line 3: 'h.Full' still owns 'box 1 from line 3' at the end of the program on line 3" }]);
        });
    });

    describe("recursion", () => {
        it("reports no violations when a recursive function builds values in an arena", () => {
            const lines = [
                "item build(n: int, a: *Arena): *int -> new a.* = {",
                "    if ? {",
                "        return create(*a.*, n);",
                "    }",
                "    val inner = build(n + 1, a);",
                "    return create(*a.*, inner.* + 1);",
                "};",
                "val arena = Arena { used = 0 };",
                "val r = build(0, *arena);",
                "val c = r.*;",
            ];

            const result = runLines(lines, [false, false, true]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["c", 4]]));
        });

        it("reports no violations when every level of a failing recursion frees its box with errdefer in explicit mode", () => {
            const lines = [
                "explicit frees;",
                "item descend(depth: int): int ! = {",
                "    val b = Box(depth);",
                "    errdefer free(b);",
                "    if ? {",
                "        fail;",
                "    }",
                "    val inner = try descend(depth + 1);",
                "    free(b);",
                "    return inner;",
                "};",
                "val result = try descend(0);",
            ];

            const result = runLines(lines, [false, false, true]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map());
        });

        it("ends the run without a violation when calls nest too deeply", () => {
            const lines = ["item forever(n: int): int = {", "    return forever(n + 1);", "};", "val x = forever(0);", "val after = 1;"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map());
        });
    });

    describe("recursive structures", () => {
        const chainTypes = ["item Node[place] = structure { value: int; next: Link[place]; };", "item Link[place] = union { End: int, Next: *Node[place] -> place };"];

        const treeTypes = ["item Tree = moving union { Leaf: int, Branch: Box<Fork> };", "item Fork = moving structure { left: Tree; right: Tree; };"];

        const treeValue = "Tree.Branch(Box(Fork { left = Tree.Leaf(1), right = Tree.Branch(Box(Fork { left = Tree.Leaf(2), right = Tree.Leaf(3) })) }))";

        it("reports no violations and sums the values when a chain of nodes in an arena is walked with while and match", () => {
            const lines = [
                ...chainTypes,
                "var pool = Arena { used = 0 };",
                "val tail = create(*pool, Node { value = 3, next = Link.End(0) });",
                "val middle = create(*pool, Node { value = 2, next = Link.Next(tail) });",
                "val head = create(*pool, Node { value = 1, next = Link.Next(middle) });",
                "var total = 0;",
                "var current = head;",
                "while ? {",
                "    total = total + current.*.value;",
                "    match current.*.next {",
                "        End(end) => {",
                "        }",
                "        Next(next) => {",
                "            current = next.*;",
                "        }",
                "    }",
                "}",
            ];

            const result = runLines(lines, [true, true, true]);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 6]]));
        });

        it("reports a shared write when a node is written while a read reference to it from the previous node is still used", () => {
            const lines = [
                ...chainTypes,
                "var pool = Arena { used = 0 };",
                "val tail = createMutable(*pool, Node { value = 2, next = Link.End(0) });",
                "val head = create(*pool, Node { value = 1, next = Link.Next(*tail.*) });",
                "match head.*.next {",
                "    End(end) => {",
                "    }",
                "    Next(next) => {",
                "        val second = next.*;",
                "        tail.*.value = 9;",
                "        val seen = second.*.value;",
                "    }",
                "}",
            ];

            const result = runLines(lines);

            expect(summarize(result.violations)).toEqual([{ kind: "shared-write", line: 11 }]);
        });

        it("reports a use after free when a node is read after its arena was freed", () => {
            const lines = [
                "explicit frees;",
                ...chainTypes,
                "val pool = Arena { used = 0 };",
                "val tail = create(*pool, Node { value = 2, next = Link.End(0) });",
                "val head = create(*pool, Node { value = 1, next = Link.Next(tail) });",
                "free(pool);",
                "val first = head.*.value;",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 8, message: "line 8: follows a reference to 'region 1 from line 4[1]', which was freed with the hidden places in 'pool' when 'pool' was freed on line 7" },
            ]);
        });

        it("reports no violations when an owned tree of boxes is freed in explicit mode", () => {
            const lines = ["explicit frees;", ...treeTypes, `val tree = ${treeValue};`, "free(tree);"];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
        });

        it("reports a leak at the end of the program when an owned tree of boxes is not freed in explicit mode", () => {
            const lines = ["explicit frees;", ...treeTypes, `val tree = ${treeValue};`];

            const result = runLines(lines);

            expect(result.violations).toEqual([{ kind: "leak", line: 4, message: "line 4: 'tree.Branch' still owns 'box 1 from line 4' at the end of the program on line 4" }]);
        });

        it("reports a use after free when a reference into a subtree is followed after the tree was replaced", () => {
            const lines = [
                ...treeTypes,
                `var tree = ${treeValue};`,
                "val spare = Tree.Leaf(0);",
                "var subtree = *spare;",
                "match tree {",
                "    Leaf(leaf) => {",
                "    }",
                "    Branch(fork) => {",
                "        subtree = *fork.*.*.right;",
                "    }",
                "}",
                "tree = Tree.Leaf(5);",
                "match subtree.* {",
                "    Leaf(leaf) => {",
                "    }",
                "    Branch(fork) => {",
                "    }",
                "}",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([
                { kind: "use-after-free", line: 14, message: "line 14: follows a reference to 'box 1 from line 3.right', which was freed with the box in 'tree.Branch' when 'tree' was overwritten on line 13" },
            ]);
        });

        it("reports no violations and computes the sum when a recursive function sums a tree", () => {
            const lines = [
                ...treeTypes,
                "item sum(tree: *Tree): int = {",
                "    match tree.* {",
                "        Leaf(value) => {",
                "            return value.*;",
                "        }",
                "        Branch(fork) => {",
                "            return sum(*fork.*.*.left) + sum(*fork.*.*.right);",
                "        }",
                "    }",
                "    return 0;",
                "};",
                `val tree = ${treeValue};`,
                "val total = sum(*tree);",
            ];

            const result = runLines(lines);

            expect(result.violations).toEqual([]);
            expect(result.finalValues).toEqual(new Map([["total", 6]]));
        });
    });
});
