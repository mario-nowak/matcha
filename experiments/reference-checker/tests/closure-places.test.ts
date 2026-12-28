import { describe, expect, it } from "vitest";
import { checkProgram, type Law, type Verdict } from "../src/checker.ts";
import { parseProgram } from "../src/parser.ts";

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function expectRejection(result: Verdict, law: Law, line: number): void {
    expect(result).toMatchObject({ accepted: false, law, line });
}

const statsLines = ["item Stats = structure { hits: int; misses: int; };", "var stats = Stats { hits = 0, misses = 0 };"];

describe("closures capture places", () => {
    describe("paths resolved at creation", () => {
        it("rejects with L1 when checking a closure that follows a write reference after a second write reference to the same place", () => {
            const result = checkSource([
                "item Point = structure { x: int; y: int; };",
                "item Line = structure { from: Point; to: Point; };",
                "var v9 = Line { from = Point { x = 4, y = 5 }, to = Point { x = 5, y = 6 } };",
                "var v18 = &v9.to;",
                "var v19 = &v9.to;",
                "var v28 = () => v18.*.y;",
            ]);

            expectRejection(result, "L1 exclusive writer", 5);
        });

        it("rejects with L1 when checking a read of a name between the creation of a write reference to it and a closure that follows that reference", () => {
            const result = checkSource(["var v1 = 0 + 1;", "var v2 = v1;", "var v3 = &v1;", "var v4 = v1 + 1;", "var v7 = (v5: int) => { var v6 = v1 + 1; return *v3.*; };"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("accepts a new target for the captured reference and later calls when checking a closure over a dereferenced reference", () => {
            const result = checkSource(["var first = 0;", "var second = 0;", "var counter = &first;", "var bump = () => { counter.* = counter.* + 1; };", "counter = &second;", "counter.* = 5;", "bump();", "bump();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a write to the old target of the captured reference while the closure is still called", () => {
            const result = checkSource(["var first = 0;", "var second = 0;", "var counter = &first;", "var bump = () => { counter.* = counter.* + 1; };", "counter = &second;", "first = 5;", "bump();"]);

            expectRejection(result, "L1 exclusive writer", 6);
        });

        it("rejects with L1 when checking a write through the captured reference while the closure is still called", () => {
            const result = checkSource(["var first = 0;", "var counter = &first;", "var bump = () => { counter.* = counter.* + 1; };", "counter.* = 5;", "bump();"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });
    });

    describe("write references held by a val", () => {
        it("accepts calls when checking a closure that writes through a captured val write reference", () => {
            const result = checkSource(["var total = 0;", "val counter = &total;", "var add = (n: int) => { counter.* = counter.* + n; };", "add(2);", "add(3);", "val after = counter.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L4 when checking a call of a val closure that writes only through a captured reference", () => {
            const result = checkSource(["var total = 0;", "val counter = &total;", "val add = (n: int) => { counter.* = counter.* + n; };", "add(2);"]);

            expectRejection(result, "L4 write permission", 4);
        });

        it("rejects with L4 when checking a closure that writes through a captured read reference", () => {
            const result = checkSource(["var total = 0;", "val counter = *total;", "var add = (n: int) => { counter.* = counter.* + n; };"]);

            expectRejection(result, "L4 write permission", 3);
        });
    });

    describe("fields of one structure", () => {
        it("accepts calls in turn when checking two closures that write different fields of one structure", () => {
            const result = checkSource([
                ...statsLines,
                "var countHit = () => { stats.hits = stats.hits + 1; };",
                "var countMiss = () => { stats.misses = stats.misses + 1; };",
                "countHit();",
                "countMiss();",
                "countHit();",
                "val hits = stats.hits;",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts calls in turn when checking two closures that write different fields behind one write reference", () => {
            const result = checkSource([
                ...statsLines,
                "val view = &stats;",
                "var countHit = () => { view.*.hits = view.*.hits + 1; };",
                "var countMiss = () => { view.*.misses = view.*.misses + 1; };",
                "countHit();",
                "countMiss();",
                "countHit();",
            ]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a write to another field when checking a closure that reads one field and is called later", () => {
            const result = checkSource([...statsLines, "val readHits = () => stats.hits;", "stats.misses = 4;", "val hits = readHits();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking two closures that write the same field while the first is still called", () => {
            const result = checkSource([...statsLines, "var countHit = () => { stats.hits = stats.hits + 1; };", "var countAgain = () => { stats.hits = stats.hits + 2; };", "countHit();"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L2 when checking one closure that writes a field and reads the same field through a captured read reference", () => {
            const result = checkSource([...statsLines, "val view = *stats;", "var copyHits = () => { stats.hits = view.*.hits + 1; };", "copyHits();"]);

            expectRejection(result, "L2 stable reader", 4);
        });

        it("rejects with L1 when checking a new value for the whole structure while a closure over one field is still called", () => {
            const result = checkSource([...statsLines, "var countHit = () => { stats.hits = stats.hits + 1; };", "stats = Stats { hits = 5, misses = 5 };", "countHit();"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });
    });

    describe("boxes and indexes", () => {
        it("accepts a read of the box after the last call when checking a closure that writes into a captured box", () => {
            const result = checkSource(["var boxed = Box(1);", "var bump = () => { boxed.* = boxed.* + 1; };", "bump();", "bump();", "val after = boxed.*;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a new box for the name while a closure that writes into the old box is still called", () => {
            const result = checkSource(["var boxed = Box(1);", "var bump = () => { boxed.* = boxed.* + 1; };", "boxed = Box(5);", "bump();"]);

            expectRejection(result, "L1 exclusive writer", 3);
        });

        it("rejects with L4 when checking a closure that writes into a box held by a val", () => {
            const result = checkSource(["val boxed = Box(1);", "var bump = () => { boxed.* = boxed.* + 1; };"]);

            expectRejection(result, "L4 write permission", 2);
        });

        it("accepts calls when checking a closure that writes an element through a captured slice", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var values = mutableItems(numbers);", "var bump = () => { values[0] = values[0] + 1; };", "bump();", "bump();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a read through the captured slice while a closure that writes an element is still called", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var values = mutableItems(numbers);", "var bump = () => { values[0] = values[0] + 1; };", "val second = values[1];", "bump();"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });

        it("rejects with L1 when checking an append to the list while a closure that writes an element through a slice is still called", () => {
            const result = checkSource(["var numbers = List(1, 2);", "var values = mutableItems(numbers);", "var bump = () => { values[0] = values[0] + 1; };", "append(numbers, 3);", "bump();"]);

            expectRejection(result, "L1 exclusive writer", 4);
        });
    });

    describe("nested closures", () => {
        it("accepts calls when checking a closure that creates and calls an inner closure over a captured reference", () => {
            const result = checkSource(["var total = 0;", "val counter = &total;", "var outer = () => {", "    var inner = () => { counter.* = counter.* + 1; };", "    inner();", "};", "outer();", "outer();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects with L1 when checking a write to the target of a reference that an inner closure captures while the outer closure is still called", () => {
            const result = checkSource(["var total = 0;", "val counter = &total;", "var outer = () => {", "    var inner = () => { counter.* = counter.* + 1; };", "    inner();", "};", "outer();", "total = 5;", "outer();"]);

            expectRejection(result, "L1 exclusive writer", 8);
        });

        it("accepts a new target for the reference when checking an outer closure whose inner closure captures through it", () => {
            const result = checkSource(["var first = 0;", "var second = 0;", "var counter = &first;", "var outer = () => {", "    var inner = () => { counter.* = counter.* + 1; };", "    inner();", "};", "counter = &second;", "outer();"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts calls in turn when checking two outer closures whose inner closures write different fields", () => {
            const result = checkSource([
                ...statsLines,
                "var countHit = () => {",
                "    var inner = () => { stats.hits = stats.hits + 1; };",
                "    inner();",
                "};",
                "var countMiss = () => {",
                "    var inner2 = () => { stats.misses = stats.misses + 1; };",
                "    inner2();",
                "};",
                "countHit();",
                "countMiss();",
                "countHit();",
            ]);

            expect(result).toEqual({ accepted: true });
        });
    });
});
