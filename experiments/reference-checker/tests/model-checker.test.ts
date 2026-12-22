import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { interpret } from "../src/interpreter.ts";
import { checkProgram, type Verdict } from "../src/model/checker.ts";
import { createCoreProgramArbitrary } from "../src/model/generator.ts";
import { UnsupportedError } from "../src/model/paths.ts";
import { parseProgram } from "../src/parser.ts";

// The new checker, built from docs/feature-designs/value-semantics/path-model.md. It covers the core of the language, functions, boxes, lists and unions.

declare const process: { env: Record<string, string | undefined> };

// A generated program is checked after every statement, so one run costs more than a run of the older fuzz test.
const runCount = Math.ceil(Number(process.env.FUZZ_RUNS ?? 2000) / 5);
const seed = process.env.FUZZ_SEED === undefined ? undefined : Number(process.env.FUZZ_SEED);

const writers = ["var x = 1;", "var y = 2;", "var z = 3;", "var a = &x;", "var b = &y;"];

function checkSource(lines: string[]): Verdict {
    return checkProgram(parseProgram(lines.join("\n")));
}

function findViolations(lines: string[], choices: boolean[] = []): string[] {
    return interpret(parseProgram(lines.join("\n")), choices).violations.map((violation) => violation.kind);
}

describe("model checker", () => {
    describe("L1 exclusive writer", () => {
        it("rejects a write to the target while the write reference is still in use", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "x = 2;", "w.* = 3;"]);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 3 });
        });

        it("accepts a write to another field through the same reference", () => {
            const result = checkSource(["item Stock = structure { count: int; total: int; };", "var depot = Stock { count = 1, total = 2 };", "val keeper = &depot;", "val held = &keeper.*.count;", "keeper.*.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("keeps the first target locked when the reference on the way gets a new target", () => {
            const lines = [...writers, "val held = &a.*;", "a = &z;", "x = 4;", "held.* = 5;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 8 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("rejects a write when each branch derives the references in the other direction", () => {
            const lines = [...writers, "var m = &z;", "if ? {", "    m = &a.*;", "    b = &m.*;", "    m = &z;", "} else {", "    b = &x;", "    a = &b.*;", "}", "a.* = 2;", "b.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 15 });
            expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
        });

        it("keeps every reference locked that a longer path followed", () => {
            const lines = [...writers, "val outer = &a;", "val held = &outer.*.*;", "a.* = 2;", "held.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 8 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("accepts another field of the target when the reference on the way is no longer used", () => {
            const result = checkSource(["item Stock = structure { count: int; total: int; };", "var depot = Stock { count = 1, total = 2 };", "val keeper = &depot;", "val held = &keeper.*.count;", "depot.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("still locks a place after a write through a reference to it", () => {
            const lines = [...writers, "a.* = 7;", "z = x;", "a.* = 8;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 7 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("accepts a reference that is replaced by one reached through itself", () => {
            const result = checkSource([...writers, "val outer = &a;", "outer.* = &outer.*.*;", "a.* = 1;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("keeps the old target locked when a store may have gone to another reference", () => {
            const lines = [...writers, "var outer = &a;", "if ? {", "    outer = &b;", "}", "outer.* = &z;", "x = 5;", "a.* = 6;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 11 });
            expect(findViolations(lines, [true])).toEqual(["unique-alias"]);
        });
    });

    describe("L2 stable reader", () => {
        it("rejects a write to the target while the read reference is still in use", () => {
            const result = checkSource(["var x = 1;", "val r = *x;", "x = 2;", "val v = r.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
        });

        it("counts a borrow of a reference as a use of the reference", () => {
            const lines = ["var x = 1;", "val r = *x;", "x = 2;", "val rr = *r;", "val v = rr.*.*;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
            expect(findViolations(lines)).toEqual(["shared-write"]);
        });

        it("accepts a new value for a reference that was only read to reach the target", () => {
            const result = checkSource(["var x = 1;", "var r = *x;", "val rr = *r;", "r = *rr.*.*;", "val v = r.*;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("L3 no dangling", () => {
        it("rejects the end of a block while a reference into the block is still in use", () => {
            const result = checkSource(["var x = 1;", "var r = *x;", "{", "    val inner = 2;", "    r = *inner;", "}", "val v = r.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L3 no dangling", line: 6 });
        });

        it("accepts the end of a reference that was only on the way to the target", () => {
            const result = checkSource(["var x = 1;", "var y = 2;", "var held = &y;", "{", "    val inner = &x;", "    held = &inner.*;", "}", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("L4 write permission", () => {
        it("rejects a write through a read reference", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "val r = *w;", "r.*.* = 2;"]);

            expect(result).toMatchObject({ accepted: false, law: "L4 write permission", line: 4 });
        });
    });

    describe("L5 one owner", () => {
        it("rejects a moved name when it is used again", () => {
            const result = checkSource(["var x = 1;", "val w = &x;", "val moved = w;", "w.* = 2;"]);

            expect(result).toMatchObject({ accepted: false, law: "L5 one owner", line: 4 });
        });

        it("rejects a move while a reference through the moved value is still in use", () => {
            const lines = ["var x = 1;", "var w = &x;", "val held = &w.*;", "val moved = w;", "moved.* = 2;", "held.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 4 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });
    });

    describe("calls", () => {
        const stock = ["item Stock = structure { count: int; total: int; };", "item countOf(stock: &Stock): &int -> stock.*.count = { return &stock.*.count; };", "var depot = Stock { count = 1, total = 2 };"];

        it("locks only the place that the arrow names", () => {
            const result = checkSource([...stock, "val held = countOf(&depot);", "depot.total = 5;", "held.* = 3;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects a write to the place that the arrow names while the result is in use", () => {
            const lines = [...stock, "val held = countOf(&depot);", "depot.count = 5;", "held.* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 5 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("locks every place that the result may point at", () => {
            const result = checkSource(["item pick(first: *int, second: *int): *int -> first.*, second.* = { return first; };", "var a = 1;", "var b = 2;", "val chosen = pick(*a, *b);", "b = 3;", "val v = chosen.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 5 });
        });

        it("keeps an argument locked while the later arguments are evaluated", () => {
            const result = checkSource(["item pair(p: &int, q: *int): unit = { };", "var x = 1;", "pair(&x, *x);"]);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 3 });
        });

        it("keeps the old and the new target locked after a store in the function", () => {
            const declarations = ["item select(slot: &*int -> other.*, other: *int): unit = { slot.* = other; };", "var a = 1;", "var b = 2;", "var chosen = *a;", "select(&chosen, *b);"];

            const results = ["a = 3;", "b = 3;"].map((write) => checkSource([...declarations, write, "val v = chosen.*;"]));

            expect(results).toMatchObject([
                { accepted: false, law: "L2 stable reader", line: 6 },
                { accepted: false, law: "L2 stable reader", line: 6 },
            ]);
        });

        it("accepts a second call that moves the same reference forward", () => {
            const result = checkSource(["item advance(cursor: &&int -> cursor.*.*): unit = { cursor.* = &cursor.*.*; };", "var x = 1;", "var w = &x;", "advance(&w);", "advance(&w);", "w.* = 2;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("boxes and lists", () => {
        const list = ["var x = 1;", "var y = 2;", "var l = List(&x, &y);"];

        it("accepts borrows of two fields of the value in one box", () => {
            const result = checkSource(["item Pair = structure { left: int; right: int; };", "var b = Box(Pair { left = 1, right = 2 });", "val left = &b.*.left;", "b.*.right = 3;", "left.* = 4;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects a new value for a box while a reference into the old value is in use", () => {
            const lines = ["var b = Box(1);", "val r = *b.*;", "b = Box(2);", "val v = r.*;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
            expect(findViolations(lines)).not.toEqual([]);
        });

        it("rejects the end of a box while a reference to its value is in use", () => {
            const result = checkSource(["var x = 1;", "var r = *x;", "{", "    val b = Box(2);", "    r = *b.*;", "}", "val v = r.*;"]);

            expect(result).toMatchObject({ accepted: false, law: "L3 no dangling", line: 6 });
        });

        it("rejects an append while a reference to an element is in use", () => {
            const lines = ["var l = List(1, 2);", "val s = items(l);", "val e = *s[0];", "append(l, 3);", "val v = e.*;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 4 });
            expect(findViolations(lines)).not.toEqual([]);
        });

        it("rejects an append in a loop over the same list", () => {
            const result = checkSource(["var l = List(1, 2);", "for e in items(l) {", "    append(l, e.*);", "}"]);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
        });

        it("keeps the targets of the other elements locked after a store into one element", () => {
            const lines = [...list, "var z = 3;", "val s = mutableItems(l);", "s[0] = &z;", "y = 5;", "s[1].* = 6;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 7 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("rejects the use of two elements when one was reached through the other", () => {
            const lines = [...list, "val s = mutableItems(l);", "s[1] = &s[0].*;", "s[0].* = 2;", "s[1].* = 3;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L1 exclusive writer", line: 6 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("accepts writes through the elements that a drain loop takes out", () => {
            const result = checkSource([...list, "for w in drain(l) {", "    w.* = 5;", "}", "x = 6;"]);

            expect(result).toEqual({ accepted: true });
        });

        it("accepts a swap of two elements", () => {
            const result = checkSource([...list, "var z = 3;", "val s = mutableItems(l);", "val first = replace(&s[0], &z);", "s[1] = first;", "s[0].* = 4;", "s[1].* = 5;"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    describe("unions", () => {
        const shape = ["item Shape = union { Circle: int, Spot: *int };", "var shape = Shape.Circle(5);"];

        it("accepts a write through the binding of a match", () => {
            const result = checkSource([...shape, "match &shape {", "    Circle(radius) => { radius.* = 6; }", "    Spot(spot) => { val seen = spot.*.*; }", "}", "shape = Shape.Circle(7);"]);

            expect(result).toEqual({ accepted: true });
        });

        it("rejects another case for the union while the binding is in use", () => {
            const lines = [...shape, "match shape {", "    Circle(radius) => {", "        shape = Shape.Circle(6);", "        val seen = radius.*;", "    }", "    Spot(spot) => { }", "}"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 5 });
            expect(findViolations(lines)).not.toEqual([]);
        });

        it("keeps the target of a payload locked while the union is in use", () => {
            const lines = ["item Shape = union { Circle: int, Spot: *int };", "var a = 1;", "val shape = Shape.Spot(*a);", "a = 2;", "match shape {", "    Circle(radius) => { }", "    Spot(spot) => { val seen = spot.*.*; }", "}"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 4 });
            expect(findViolations(lines)).toEqual(["shared-write"]);
        });
    });

    describe("L6 honest signature", () => {
        it("rejects a function that links two elements of the caller's list", () => {
            const lines = ["item link(s: [&]&int): unit = {", "    s[1] = &s[0].*;", "};", "var x = 1;", "var y = 2;", "var l = List(&x, &y);", "link(mutableItems(l));", "val t = mutableItems(l);", "t[0].* = 5;", "t[1].* = 6;"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L6 honest signature", line: 3 });
            expect(findViolations(lines)).toEqual(["unique-alias"]);
        });

        it("rejects a result that points where no arrow says", () => {
            const result = checkSource(["item second(a: *int, b: *int): *int -> a.* = {", "    return b;", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "L6 honest signature", line: 2 });
        });

        it("rejects an early return that points where no arrow says", () => {
            const result = checkSource(["item second(a: *int, b: *int): *int -> a.* = {", "    if ? {", "        return b;", "    }", "    return a;", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "L6 honest signature", line: 3 });
        });

        it("rejects a store that the parameter does not announce", () => {
            const result = checkSource(["item select(slot: &*int, other: *int): unit = {", "    slot.* = other;", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "L6 honest signature", line: 3 });
        });

        it("rejects a reference to a local with the rule for dangling references", () => {
            const result = checkSource(["item leak(input: *int): *int -> input.* = {", "    val local = 5;", "    return *local;", "};"]);

            expect(result).toMatchObject({ accepted: false, law: "L3 no dangling", line: 3 });
        });

        it("rejects a function that hands out a reader and a writer of the same place", () => {
            const lines = ["item split(slot: &*int -> value.*, value: &int): &int -> value.* = {", "    slot.* = *value.*;", "    return &value.*;", "};"];

            const result = checkSource(lines);

            expect(result).toMatchObject({ accepted: false, law: "L2 stable reader", line: 3 });
        });

        it("accepts a write to another field while a borrow through the parameter is in use", () => {
            const result = checkSource(["item Stock = structure { count: int; total: int; };", "item work(keeper: &Stock): unit = {", "    val held = &keeper.*.count;", "    keeper.*.total = 5;", "    held.* = 3;", "};"]);

            expect(result).toEqual({ accepted: true });
        });
    });

    it("refuses programs outside the core instead of giving a verdict", () => {
        const program = parseProgram("var arena = Arena();");

        expect(() => checkProgram(program)).toThrow(UnsupportedError);
    });

    it("accepts no program that breaks at run time when growing random programs along its border", () => {
        const isAccepted = (source: string): boolean => checkProgram(parseProgram(source)).accepted;

        fc.assert(
            fc.property(createCoreProgramArbitrary(isAccepted), ({ source, choices }) => {
                const program = parseProgram(source);
                const violations = checkProgram(program).accepted ? interpret(program, choices).violations : [];
                if (violations.length > 0) {
                    throw new Error(`hole: the model checker accepts a program that breaks at run time\n${source}\nchoices: ${JSON.stringify(choices)}\n${violations.map((violation) => violation.message).join("\n")}`);
                }
            }),
            { numRuns: runCount, seed },
        );

        expect(true).toBe(true);
    }, runCount * 300);
});
