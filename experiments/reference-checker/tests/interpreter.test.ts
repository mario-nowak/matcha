import { describe, expect, it } from "vitest";
import { interpret, type Violation } from "../src/interpreter.ts";
import { parseProgram } from "../src/parser.ts";
import { checkTypes } from "../src/types.ts";

function runLines(lines: string[], choices?: boolean[]) {
    return interpret(parseProgram(lines.join("\n")), choices);
}

// The type pass fills in the type arguments of generic calls.
function runCheckedLines(lines: string[], choices?: boolean[]) {
    const program = parseProgram(lines.join("\n"));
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
            const lines = ["item Holder = structure { target: *int; spare: int; };", "var a = 1;", "val holder = Holder { target = *a, spare = 2 };", "val copy = holder;", "a = 3;", "val b = copy.target.*;"];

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
            const lines = [pointItem, "item expose(point: Point): *Point -> point.* = {", "    return *point;", "};", "var cursor = Point { x = 1, y = 2 };", "val r = expose(cursor);", "val b = r.*.x;"];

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
                "item Selection = structure { target: *Point; };",
                "item select(^selection: &Selection { target -> point.* }, point: *Point): unit = {",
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
    describe("generics", () => {
        const firstLines = ["item first<T: Copyable>(items: []T): T -> items[_].* = {", "    return items[0];", "};"];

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

        const keepLines = ["item keep<T>(list: &List<T> -> value.*, ^value: T): unit = {", "    append(list.*, value);", "};"];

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
});
